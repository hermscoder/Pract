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
from mathutils import Vector
import importlib
import math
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


# Grip hands. Hands are not a focus, so every clip gets one fixed hand shape
# instead of procedural fingers: a relaxed grip around an invisible cylinder, so a
# sword, knife or pistol handle can be placed in the hand without touching it.
# The shape comes from the hand's geometry, not from how the rig orients its
# finger bones: the fingers are made parallel, then each joint angle is searched
# so the finger joints sit evenly around the cylinder; likewise the thumb wraps
# the other side.
GRIP_RADIUS = 0.016                 # m: handle radius (~3.2 cm grip)
FINGER_RADIUS = 0.008               # m: finger bone to skin
PALM_DEPTH = 0.012                  # m: knuckle bone to palm skin
FINGERS = ("Index", "Middle", "Ring", "Pinky")
GRIP_INFO = {}                      # side -> (axis point, axis dir) in Hand bone space; for docs/weapons


def _grip_frame(bones, p, sg):
    hand, idx, mid, pnk = (bones.get(p + s) for s in ("", "Index1", "Middle1", "Pinky1"))
    if not (hand and idx and mid and pnk):
        return None
    hd = (mid.head_local - hand.head_local).normalized()          # along the hand
    fw = idx.head_local - pnk.head_local                           # across the knuckles
    fw = (fw - hd * fw.dot(hd)).normalized()
    palm = (-sg * fw.cross(hd)).normalized()                       # out of the palm
    centre = mid.head_local + palm * (PALM_DEPTH + GRIP_RADIUS)    # handle axis passes here
    axis = (idx.head_local - pnk.head_local).normalized()          # handle runs along the knuckle
    return hand, hd, axis, palm, centre                             # line: diagonal, like a real grip


def _axis_dist(pt, centre, fw):
    v = pt - centre
    return (v - fw * v.dot(fw)).length


def _fist_pose(rig):
    """{bone name: Euler XYZ} (rotation relative to rest) for both hands gripping."""
    import itertools
    from mathutils import Quaternion
    bones = rig.data.bones
    pose = {}
    want = GRIP_RADIUS + FINGER_RADIUS

    def local_rot(bone, posed, posed_of):
        rest = bone.matrix_local.to_3x3()
        par = bone.parent
        prest = par.matrix_local.to_3x3() if par else rest.copy().identity()
        pposed = posed_of.get(par.name, prest) if par else prest
        return (rest.inverted() @ prest @ pposed.inverted() @ posed).to_quaternion()

    for side, sg in (("Left", 1.0), ("Right", -1.0)):
        p = "mixamorig:" + side + "Hand"
        frame = _grip_frame(bones, p, sg)
        if not frame:
            continue
        hand, hd, fw, palm, centre = frame
        curl_axis = hd.cross(palm).normalized()             # fingers curl straight, around the handle
        posed_of = {}
        GRIP_INFO[side] = (hand.matrix_local.inverted() @ centre,
                           (hand.matrix_local.to_3x3().inverted() @ fw).normalized())

        for f in FINGERS:
            chain = [bones.get(p + f + str(j)) for j in (1, 2, 3)]
            if not all(chain):
                continue
            d1 = (chain[0].matrix_local.to_3x3() @ Vector((0, 1, 0))).normalized()
            swing = d1.rotation_difference(hd).to_matrix()
            rests = [swing @ b.matrix_local.to_3x3() for b in chain]
            dirs = [(r @ Vector((0, 1, 0))).normalized() for r in rests]
            lens = [b.length for b in chain]

            def joints(angles):
                pt, tot, out = chain[0].head_local.copy(), 0.0, []
                for a, d, L in zip(angles, dirs, lens):
                    tot += a
                    pt = pt + Quaternion(curl_axis, math.radians(tot)) @ d * L
                    out.append(pt)
                return out

            best = None
            for angles in itertools.product(range(0, 101, 5), repeat=3):
                err = sum((_axis_dist(q, centre, fw) - want) ** 2 for q in joints(angles))
                if best is None or err < best[0]:
                    best = (err, angles)
            tot = 0.0
            for b, r, a in zip(chain, rests, best[1]):
                tot += a
                posed = Quaternion(curl_axis, math.radians(tot)).to_matrix() @ r
                pose[b.name] = local_rot(b, posed, posed_of).to_euler("XYZ")
                posed_of[b.name] = posed
            print("GRIP", side, f, best[1])
    return pose


def _fit_thumbs(rig, pose):
    """Search thumb bends so the thumb wraps the handle opposite the fingers."""
    import itertools
    from mathutils import Quaternion
    bones, pbs = rig.data.bones, rig.pose.bones
    want = GRIP_RADIUS + FINGER_RADIUS
    for side, sg in (("Left", 1.0), ("Right", -1.0)):
        p = "mixamorig:" + side + "Hand"
        frame = _grip_frame(bones, p, sg)
        names = [p + "Thumb%d" % j for j in (1, 2, 3)]
        if not frame or not all(n in bones for n in names):
            continue
        hand, hd, fw, palm, centre = frame
        idx2 = pbs[p + "Index2"]
        best = None
        for t1, t2, t3, mix in itertools.product((0, 15, 30, 45), (0, 15, 30, 45), (0, 15, 30, 45),
                                                (-0.5, 0.0, 0.5, 1.0)):
            across = (palm * mix - fw).normalized()
            for n, deg in zip(names, (t1, t2, t3)):
                b = bones[n]
                rest = b.matrix_local.to_3x3()
                d = (rest @ Vector((0, 1, 0))).normalized()
                axis = d.cross(across)
                local = (rest.inverted() @ axis.normalized()).normalized() if axis.length > 1e-6 else Vector((1, 0, 0))
                pbs[n].rotation_mode = "XYZ"
                pbs[n].rotation_euler = Quaternion(local, math.radians(deg)).to_euler("XYZ")
            bpy.context.view_layer.update()
            pts = [pbs[names[1]].head, pbs[names[2]].head, pbs[names[2]].tail]
            err = sum((_axis_dist(q, centre, fw) - want) ** 2 for q in pts)
            err += 0.3 * (pbs[names[2]].tail - idx2.head).length ** 2      # thumb tip meets the index
            if best is None or err < best[0]:
                best = (err, [pbs[n].rotation_euler.copy() for n in names], (t1, t2, t3, mix))
        for n, e in zip(names, best[1]):
            pose[n] = e
        print("GRIP", side, "Thumb", best[2])
    return pose


def grip_pose(rig):
    """Grip pose for both hands, evaluated on a clean rest pose."""
    if rig.animation_data:
        rig.animation_data.action = None
    for pb in rig.pose.bones:            # clean rest pose; rotation modes untouched
        pb.rotation_quaternion = (1, 0, 0, 0)
        pb.rotation_euler = (0, 0, 0)
        pb.location = (0, 0, 0)
    pose = _fist_pose(rig)
    for pb in rig.pose.bones:
        if pb.name in pose:
            pb.rotation_mode = "XYZ"     # finger bones only
            pb.rotation_euler = pose[pb.name]
    return _fit_thumbs(rig, pose)


def add_grip_probes(rig):
    """Debug only: a rod of GRIP_RADIUS along each grip axis, skinned to the hand."""
    for side, (pt, ax) in GRIP_INFO.items():
        hand = rig.data.bones["mixamorig:%sHand" % side]
        bpy.ops.mesh.primitive_cylinder_add(radius=GRIP_RADIUS, depth=0.16, vertices=16)
        rod = bpy.context.active_object
        rod.name = "grip_probe_" + side
        m = hand.matrix_local
        rod.matrix_world = rig.matrix_world @ m @ ax.to_track_quat("Z", "Y").to_matrix().to_4x4()
        rod.matrix_world.translation = rig.matrix_world @ (m @ Vector(pt))
        vg = rod.vertex_groups.new(name=hand.name)
        vg.add(list(range(len(rod.data.vertices))), 1.0, "REPLACE")
        rod.parent = rig
        rod.matrix_parent_inverse = rig.matrix_world.inverted()
        rod.modifiers.new("Armature", "ARMATURE").object = rig


def fist_hands(rig, actions):
    """Replace finger motion in every action with the constant grip pose."""
    pose = grip_pose(rig)
    fingers = [pb for pb in rig.pose.bones if pb.name in pose]
    rig.animation_data_create()
    for act in actions:
        rig.animation_data.action = act
        start, end = act.frame_range
        for pb in fingers:
            pb.rotation_mode = "XYZ"
            pb.rotation_euler = pose[pb.name]
            path = 'pose.bones["%s"]' % pb.name
            for fc in [fc for fc in _fcurves(act) if fc.data_path.startswith(path)]:
                _remove_fcurve(act, fc)
            for frame in (start, end):
                pb.keyframe_insert("rotation_euler", frame=frame, group=pb.name)
    rig.animation_data.action = None


# Clips whose fists should be turned thumb-up (palms facing the body), like a
# real run. The twist is found per arm by measuring which way the palm faces.
THUMB_UP_CLIPS = ("run",)
TWIST_SHARE = (("ForeArm", 0.5), ("Hand", 0.5))   # split so the wrist does not wring


def _palm_inward(rig, side, sg):
    """How much the posed palm faces the body's midline (1 = straight at it)."""
    pb = rig.pose.bones
    p = "mixamorig:" + side + "Hand"
    hand, idx, mid, pnk = (pb[p + s].head for s in ("", "Index1", "Middle1", "Pinky1"))
    hd = (mid - hand).normalized()
    fw = idx - pnk
    fw = (fw - hd * fw.dot(hd)).normalized()
    palm = (-sg * fw.cross(hd)).normalized()
    inward = Vector((-1.0 if hand.x > 0 else 1.0, 0.0, 0.0))
    return palm.dot(inward)


def _set_rot(pb, q, prev=None):
    if pb.rotation_mode == "QUATERNION":
        pb.rotation_quaternion = q
        return "rotation_quaternion"
    pb.rotation_euler = q.to_euler(pb.rotation_mode, prev) if prev else q.to_euler(pb.rotation_mode)
    return "rotation_euler"


def thumb_up_fists(rig, act):
    """Twist forearm + hand in every frame of `act` so the fists stand thumb-up."""
    from mathutils import Quaternion
    scene = bpy.context.scene
    rig.animation_data.action = act
    frames = list(range(int(act.frame_range[0]), int(act.frame_range[1]) + 1))
    sides = (("Left", 1.0), ("Right", -1.0))
    names = {s: ["mixamorig:%s%s" % (s, b) for b, _ in TWIST_SHARE] for s, _ in sides}
    base = {}
    for f in frames:
        scene.frame_set(f)
        for s, _ in sides:
            for n in names[s]:
                base[(n, f)] = rig.pose.bones[n].matrix_basis.to_quaternion()

    def pose_at(s, f, deg):
        for n, (_, share) in zip(names[s], TWIST_SHARE):
            twist = Quaternion((0.0, 1.0, 0.0), math.radians(deg * share))
            _set_rot(rig.pose.bones[n], base[(n, f)] @ twist)

    best = {}
    sample = frames[::max(1, len(frames) // 8)]
    for s, sg in sides:
        scores = []
        for deg in range(-150, 151, 5):
            total = 0.0
            for f in sample:
                scene.frame_set(f)
                pose_at(s, f, deg)
                bpy.context.view_layer.update()
                total += _palm_inward(rig, s, sg)
            scores.append((total / len(sample), deg))
        best[s] = max(scores)
        print("THUMB_UP", act.name, s, "twist %d deg, palm-inward %.2f" % (best[s][1], best[s][0]))

    for s, _ in sides:
        for n in names[s]:
            for fc in [fc for fc in _fcurves(act) if fc.data_path in
                       ('pose.bones["%s"].rotation_quaternion' % n, 'pose.bones["%s"].rotation_euler' % n)]:
                _remove_fcurve(act, fc)
    prev = {}
    for f in frames:
        for s, _ in sides:
            deg = best[s][1]
            for n, (_, share) in zip(names[s], TWIST_SHARE):
                pb = rig.pose.bones[n]
                q = base[(n, f)] @ Quaternion((0.0, 1.0, 0.0), math.radians(deg * share))
                path = _set_rot(pb, q, prev.get(n))
                if path == "rotation_euler":
                    prev[n] = pb.rotation_euler.copy()
                pb.keyframe_insert(path, frame=f, group=n)
    rig.animation_data.action = None


# Idle stance: one hand on the hip (elbow out), the other arm hanging loose a
# little away from the body, ready to hold a weapon. Layered on the baked idle,
# so its breathing and sway stay. The hip hand is placed by two-bone IK each
# frame, relative to the hips, so it rides along with the body.
HAND_ON_HIP_CLIPS = {"idle": "Left"}       # clip -> side whose hand goes on the hip
HIP_HAND = (0.10, 0.10, -0.02)             # m from the hip joint: out, up, forward(+)/back(-)
HANG_OUT_DEG = 12.0                        # the free arm swings this far from the body
STANCE_DEG = 4.5                           # each leg swings out: wider, planted stance


def _body_axes(rig):
    """Armature-space unit vectors: up, forward (toes), and left (+X side of LeftUpLeg)."""
    b = rig.data.bones
    up = Vector((0, 0, 1))
    fwd = b["mixamorig:LeftToeBase"].head_local - b["mixamorig:LeftFoot"].head_local
    fwd = (fwd - up * fwd.dot(up)).normalized()
    left = b["mixamorig:LeftUpLeg"].head_local - b["mixamorig:Hips"].head_local
    left = (left - up * left.dot(up) - fwd * left.dot(fwd)).normalized()
    return up, fwd, left


def _aim(pb, target):
    """Turn a pose bone (shortest arc, keeping its roll) so its tail points at target."""
    cur = pb.matrix.copy()
    rot = (pb.tail - pb.head).normalized().rotation_difference((target - pb.head).normalized())
    new = (rot.to_matrix() @ cur.to_3x3()).to_4x4()
    new.translation = cur.translation
    pb.matrix = new
    bpy.context.view_layer.update()


def _key_rot(pb, frame):
    path = "rotation_quaternion" if pb.rotation_mode == "QUATERNION" else "rotation_euler"
    pb.keyframe_insert(path, frame=frame, group=pb.name)


def hand_on_hip(rig, act, side):
    """Pose `side` hand on the hip and swing the other arm out, in every frame of `act`."""
    from mathutils import Matrix
    scene, b, pbs = bpy.context.scene, rig.data.bones, rig.pose.bones
    up, fwd, left = _body_axes(rig)
    sgn = 1.0 if side == "Left" else -1.0
    out = left * sgn
    hip = b["mixamorig:%sUpLeg" % side].head_local
    target_rest = hip + out * HIP_HAND[0] + up * HIP_HAND[1] + fwd * HIP_HAND[2]
    hips_rest = b["mixamorig:Hips"].matrix_local
    target_local = hips_rest.inverted() @ target_rest
    arm, fore = pbs["mixamorig:%sArm" % side], pbs["mixamorig:%sForeArm" % side]
    other = "Right" if side == "Left" else "Left"
    free = pbs["mixamorig:%sArm" % other]
    rig.animation_data.action = act
    for f in range(int(act.frame_range[0]), int(act.frame_range[1]) + 1):
        scene.frame_set(f)
        hips_m = pbs["mixamorig:Hips"].matrix
        fwd_now = (hips_m.to_3x3() @ (hips_rest.to_3x3().inverted() @ fwd)).normalized()
        legs = []
        for leg, sg_leg in (("Left", 1.0), ("Right", -1.0)):   # swing legs out, feet stay flat
            thigh, foot = pbs["mixamorig:%sUpLeg" % leg], pbs["mixamorig:%sFoot" % leg]
            foot_rot = foot.matrix.to_3x3().copy()
            rot = Matrix.Rotation(math.radians(STANCE_DEG) * sg_leg * (1.0 if left.dot(Vector((1, 0, 0))) >= 0 else -1.0),
                                  3, fwd_now)
            m = thigh.matrix.copy()
            new = (rot @ m.to_3x3()).to_4x4()
            new.translation = m.translation
            thigh.matrix = new
            bpy.context.view_layer.update()
            fm = foot_rot.to_4x4()
            fm.translation = foot.matrix.translation
            foot.matrix = fm
            bpy.context.view_layer.update()
            legs += [thigh, foot]
        H = hips_m @ target_local                                   # wrist target
        S = arm.head.copy()
        a, c = arm.length, fore.length
        d = min((H - S).length, a + c - 1e-4)
        u = (H - S).normalized()
        pole = (hips_m.to_3x3() @ (hips_rest.to_3x3().inverted() @ (out - fwd * 0.4))).normalized()
        n = (pole - u * pole.dot(u)).normalized()                   # elbow bends out and back
        x = (a * a - c * c + d * d) / (2 * d)
        E = S + u * x + n * math.sqrt(max(a * a - x * x, 0.0))
        _aim(arm, E)
        _aim(fore, S + u * d)
        # Free arm: swing out from the body about the forward axis.
        m = free.matrix.copy()
        side_out = (hips_m.to_3x3() @ (hips_rest.to_3x3().inverted() @ -out)).normalized()
        for sign in (1.0, -1.0):                                    # pick the way that swings out
            rot = Matrix.Rotation(math.radians(HANG_OUT_DEG) * sign, 3, fwd_now)
            tip = free.head + rot @ (free.tail - free.head)
            if (tip - free.tail).dot(side_out) > 0:
                break
        new = (rot @ m.to_3x3()).to_4x4()
        new.translation = m.translation
        free.matrix = new
        bpy.context.view_layer.update()
        for pb in [arm, fore, free] + legs:
            _key_rot(pb, f)
    rig.animation_data.action = None
    print("HAND_ON_HIP", act.name, side)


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
    for act in keep:
        if act.name in HAND_ON_HIP_CLIPS:
            hand_on_hip(rig, act, HAND_ON_HIP_CLIPS[act.name])
        if act.name in THUMB_UP_CLIPS:
            thumb_up_fists(rig, act)
    print("ANIMATIONS", sorted(a.name for a in keep))


# Only these need see-through edges. Everything else is exported opaque: a
# blended body/shirt/jeans makes the engine sort whole meshes, so skin or socks
# can draw on top of the clothes (spots and patches).
SEE_THROUGH_TYPES = ("Hair", "Eyebrows", "Eyelashes")


def make_opaque(objs, object_type):
    """Cut the alpha link on every material of non-hair meshes so glTF exports OPAQUE."""
    for obj in objs:
        if obj.type != "MESH" or object_type(obj) in SEE_THROUGH_TYPES:
            continue
        for slot in obj.material_slots:
            mat = slot.material
            if not mat or not mat.use_nodes:
                continue
            for node in mat.node_tree.nodes:
                if node.type == "BSDF_PRINCIPLED":
                    alpha = node.inputs["Alpha"]
                    for link in list(alpha.links):
                        mat.node_tree.links.remove(link)
                    alpha.default_value = 1.0
            if hasattr(mat, "surface_render_method"):
                mat.surface_render_method = "DITHERED"
            if hasattr(mat, "blend_method"):
                mat.blend_method = "OPAQUE"


# Layers closer to the body hide where a later layer covers them: skin under the
# shirt, sock tops under the jeans. Without this, tight clothes let the inner
# surface poke through (spots on the shirt, white patches on the jeans).
COVER_OUT = 0.06                    # m: outer layer within this distance outside -> covered
COVER_IN = 0.015                    # m: inner surface already this far through -> covered


def _layer_depth(obj, object_type):
    """Body = 0; clothes use z_depth from their .mhclo file (higher = worn over)."""
    t = object_type(obj)
    if t in ("Proxymeshes", "Basemesh"):
        return 0
    if t != "Clothes":
        return None
    name = obj.name.split(".")[-1]                  # "runner_f.shoes05" -> "shoes05"
    AS = importlib.import_module(MPFB + ".services").AssetService
    path = AS.find_asset_absolute_path("%s/%s.mhclo" % (name, name), asset_subdir="clothes")
    if path and os.path.exists(path):
        with open(path, encoding="utf-8", errors="replace") as fh:
            for line in fh:
                if line.startswith("z_depth"):
                    return int(line.split()[1])
    return 1


def hide_covered(meshes, object_type, only=None):
    """Delete faces of each layer that a higher layer fully covers (at rest pose).

    `only` limits which meshes are trimmed (e.g. a shop item); every mesh still
    counts as a cover.
    """
    import bmesh
    from mathutils.bvhtree import BVHTree
    rig = meshes[0].parent
    rig.data.pose_position = "REST"
    deps = bpy.context.evaluated_depsgraph_get()
    depth = {o: _layer_depth(o, object_type) for o in meshes}
    layers = [o for o in meshes if depth[o] is not None]
    for inner in layers:
        if only is not None and inner not in only:
            continue
        outers = [o for o in layers if depth[o] > depth[inner]]
        if not outers:
            continue
        trees = []
        for o in outers:
            ev = o.evaluated_get(deps)
            m = ev.to_mesh()
            mw = o.matrix_world
            trees.append(BVHTree.FromPolygons([mw @ v.co for v in m.vertices], [tuple(p.vertices) for p in m.polygons]))
            ev.to_mesh_clear()
        masks = [m for m in inner.modifiers if m.type == "MASK"]
        for m in masks:                             # keep vertex indices = base mesh
            m.show_viewport = False
        deps.update()
        ev = inner.evaluated_get(deps)
        m = ev.to_mesh()
        mw, nw = inner.matrix_world, inner.matrix_world.to_3x3()
        covered = set()
        for v in m.vertices:
            co, n = mw @ v.co, (nw @ v.normal).normalized()
            for t in trees:
                if t.ray_cast(co, n, COVER_OUT)[0] is not None or t.ray_cast(co, -n, COVER_IN)[0] is not None:
                    covered.add(v.index)
                    break
        ev.to_mesh_clear()
        for m in masks:
            m.show_viewport = True
        bm = bmesh.new()
        bm.from_mesh(inner.data)
        bm.verts.ensure_lookup_table()
        doomed = [f for f in bm.faces if all(v.index in covered for v in f.verts)]
        bmesh.ops.delete(bm, geom=doomed, context="FACES_ONLY")
        loose = [v for v in bm.verts if not v.link_faces]
        bmesh.ops.delete(bm, geom=loose, context="VERTS")
        bm.to_mesh(inner.data)
        bm.free()
        inner.data.update()
        print("HIDDEN", inner.name, "depth", depth[inner], "faces", len(doomed), "under", [o.name for o in outers])
    rig.data.pose_position = "POSE"
    deps.update()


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
    if os.environ.get("GRIP_PROBE"):    # debug: a handle-sized rod in each grip
        add_grip_probes(rig)
    character = [rig] + [o for o in rig.children if o.type == "MESH"]
    hide_covered(character[1:], OS.get_object_type)
    make_opaque(character, OS.get_object_type)
    export_glb(out, character, animations=bool(anims))

    # Equipment items: fit each to the same body, export with the skeleton only.
    for mhclo, item_out in items:
        path = AS.find_asset_absolute_path(mhclo.split("/", 1)[1], asset_subdir=mhclo.split("/", 1)[0])
        # Items must be fitted against the base mesh, so rebuild it for fitting.
        clean_scene()
        # The preset's outfit is loaded too, so the item can be trimmed where the
        # outfit covers it; only the item itself is exported.
        basemesh = HS.deserialize_from_json_file(preset, settings)
        rig = basemesh.parent
        before = set(rig.children)
        HS.add_mhclo_asset(path, basemesh, asset_type="Clothes", subdiv_levels=0, material_type="MAKESKIN")
        new = [o for o in rig.children if o not in before and o.type == "MESH"]
        worn = [o for o in before if o.type == "MESH" and OS.get_object_type(o) == "Clothes"]
        hide_covered(new + worn, OS.get_object_type, only=new)
        make_opaque(new, OS.get_object_type)
        export_glb(item_out, [rig] + new)


main()
