"""Build a character from an MPFB preset and export it to GLB for Godot.

Run (headless):
  blender -b --factory-startup -P tools/blender/build_character.py -- \
      assets/characters/human.runner_f.json assets/characters/runner_f.glb \
      [--anim idle=idle@brisk --anim run=run ...] \
      [--item clothes/shoes06/shoes06.mhclo assets/characters/items/shoes06.glb ...]

Outputs
  <out.glb>         the character: skeleton + body + worn clothes/hair, skin under
                    clothes removed (MPFB delete groups are applied).
  --anim name=id    (repeatable) bake Moveset Free animation <id> onto the skeleton and
                    export it as clip <name> (names from docs/ANIMATION_CONTRACT.md).
                    Clips are in place (no root motion).
  --item mhclo glb  (repeatable) an equipment item fitted to the same body and bound
                    to the same skeleton, exported alone (skeleton + item mesh) so
                    Godot can swap it in at runtime by bone name.

Requires Blender 5.x with the MPFB and Moveset Free extensions and the MakeHuman
system asset pack. Animations made with Moveset Free are ours (no credit required).
"""

import addon_utils
import bpy
import importlib
import os
import sys

MPFB = "bl_ext.blender_org.mpfb"
MOVESET = "bl_ext.blender_org.moveset"


def args():
    a = sys.argv[sys.argv.index("--") + 1:]
    preset, out = os.path.abspath(a[0]), os.path.abspath(a[1])
    items, anims = [], []
    i = 2
    while i < len(a):
        if a[i] == "--anim":
            name, aid = a[i + 1].split("=", 1)
            anims.append((name, aid))
            i += 2
        elif a[i] == "--item":
            items.append((a[i + 1], os.path.abspath(a[i + 2])))
            i += 3
        else:
            raise SystemExit("unknown argument: " + a[i])
    return preset, out, items, anims


def clean_scene():
    for o in list(bpy.data.objects):
        bpy.data.objects.remove(o, do_unlink=True)


def select_only(objs):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.hide_set(False)
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]


# Closed fists: curl (degrees about each finger bone's local X) per joint. Hands
# are not a focus, and a fixed fist reads better than procedural fingers.
FIST = {"1": -70.0, "2": -95.0, "3": -70.0}
THUMB = {"1": (0.0, 0.0, 25.0), "2": (-35.0, 0.0, 0.0), "3": (-45.0, 0.0, 0.0)}
FINGERS = ("Index", "Middle", "Ring", "Pinky")


def _finger_rotation(bone_name):
    """Euler (radians) for a finger bone in the fist pose, or None."""
    import math
    for side in ("Left", "Right"):
        for f in FINGERS:
            for j, deg in FIST.items():
                if bone_name == "mixamorig:%sHand%s%s" % (side, f, j):
                    return (math.radians(deg), 0.0, 0.0)
        for j, (x, y, z) in THUMB.items():
            if bone_name == "mixamorig:%sHandThumb%s" % (side, j):
                sz = -1.0 if side == "Right" else 1.0
                return (math.radians(x), math.radians(y), math.radians(z) * sz)
    return None


def fist_hands(rig, actions):
    """Replace finger motion in every action with a constant closed fist."""
    fingers = [pb for pb in rig.pose.bones if _finger_rotation(pb.name) is not None]
    rig.animation_data_create()
    for act in actions:
        rig.animation_data.action = act
        start, end = act.frame_range
        for pb in fingers:
            pb.rotation_mode = "XYZ"
            pb.rotation_euler = _finger_rotation(pb.name)
            path = 'pose.bones["%s"]' % pb.name
            for fc in [fc for fc in _fcurves(act) if fc.data_path.startswith(path)]:
                _remove_fcurve(act, fc)
            for frame in (start, end):
                pb.keyframe_insert("rotation_euler", frame=frame, group=pb.name)
    rig.animation_data.action = None


def _fcurves(act):
    if hasattr(act, "fcurves"):
        return list(act.fcurves)
    out = []                                  # Blender 4.4+ layered actions
    for layer in act.layers:
        for strip in layer.strips:
            for bag in strip.channelbags:
                out.extend(bag.fcurves)
    return out


def _remove_fcurve(act, fc):
    if hasattr(act, "fcurves"):
        act.fcurves.remove(fc)
        return
    for layer in act.layers:
        for strip in layer.strips:
            for bag in strip.channelbags:
                if fc in list(bag.fcurves):
                    bag.fcurves.remove(fc)
                    return


def bake_animations(rig, anims):
    """Bake Moveset Free clips onto the rig; keep only the requested ones, renamed."""
    select_only([rig])
    assert "FINISHED" in bpy.ops.gait.create(), "Moveset did not recognise the rig"
    bpy.ops.gait.build_from_rig()          # fit poses to this body's proportions
    for _, aid in anims:
        assert "FINISHED" in bpy.ops.gait.anim_add(item="act|" + aid), aid
    assert "FINISHED" in bpy.ops.gait.bake()
    baked = {}
    for _, aid in anims:                   # Moveset names a clip <mode>_<state>
        mode, _, state = aid.partition("@")
        baked[aid] = bpy.data.actions.get(mode + "_" + (state or "normal"))
        assert baked[aid] is not None, "no baked action for " + aid
    keep = set()
    for name, aid in anims:
        act = baked[aid] if baked[aid] not in keep else baked[aid].copy()
        act.name = name
        act.use_fake_user = True
        keep.add(act)
    for act in list(bpy.data.actions):
        if act not in keep:
            bpy.data.actions.remove(act)
    rig.animation_data.action = None
    fist_hands(rig, keep)
    print("ANIMATIONS", sorted(a.name for a in keep))


def export_glb(path, objs, animations=False):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    select_only(objs)
    bpy.ops.export_scene.gltf(
        filepath=path,
        export_format="GLB",
        use_selection=True,
        export_apply=True,          # applies the clothing masks; armature stays as skin
        export_skins=True,
        export_morph=False,         # body shape is baked, no runtime morphs needed
        export_animations=animations,
        export_animation_mode="ACTIONS",
        export_force_sampling=True,
        export_reset_pose_bones=True,
        export_yup=True,
    )
    print("EXPORTED", path)


def main():
    preset, out, items, anims = args()
    addon_utils.enable(MPFB, default_set=True)
    if anims:
        addon_utils.enable(MOVESET, default_set=True)
    svc = importlib.import_module(MPFB + ".services")
    HS, AS, OS = svc.HumanService, svc.AssetService, svc.ObjectService

    clean_scene()
    settings = HS.get_default_deserialization_settings()
    settings["subdiv_levels"] = 0
    basemesh = HS.deserialize_from_json_file(preset, settings)
    rig = basemesh.parent
    assert rig and rig.type == "ARMATURE", "preset must specify a rig"

    # The proxy (game-resolution body) replaces the full base mesh.
    proxy = OS.find_object_of_type_amongst_nearest_relatives(basemesh, "Proxymeshes")
    body = proxy if proxy else basemesh
    if proxy:
        bpy.data.objects.remove(basemesh, do_unlink=True)

    if anims:
        bake_animations(rig, anims)
    character = [rig] + [o for o in rig.children if o.type == "MESH"]
    export_glb(out, character, animations=bool(anims))

    # Equipment items: fit each to the same body, export with the skeleton only.
    for mhclo, item_out in items:
        path = AS.find_asset_absolute_path(mhclo.split("/", 1)[1], asset_subdir=mhclo.split("/", 1)[0])
        # Items must be fitted against the base mesh, so rebuild it for fitting.
        clean_scene()
        basemesh = HS.deserialize_from_json_file(preset, dict(settings, load_clothes=False))
        rig = basemesh.parent
        before = set(rig.children)
        HS.add_mhclo_asset(path, basemesh, asset_type="Clothes", subdiv_levels=0, material_type="MAKESKIN")
        new = [o for o in rig.children if o not in before and o.type == "MESH"]
        export_glb(item_out, [rig] + new)


main()
