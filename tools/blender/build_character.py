"""Build a character from an MPFB preset and export it to GLB for Godot.

Run (headless):
  blender -b --factory-startup -P tools/blender/build_character.py -- \
      assets/characters/human.runner_f.json assets/characters/runner_f.glb \
      [--anim idle=idle@brisk --anim run=walk@brisk ...] \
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
from mathutils import Matrix, Vector
import importlib
import json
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


# Sword idle (`idle`): a loose, ready stance layered on Moveset's breathing idle.
# Knees slightly bent with a gentle bob, a small forward lean, feet planted wide
# (two-bone IK per leg), the free hand floating at the waist with a slow drift,
# and the sword hand low and out, palm toward the floor, the blade angled down
# and outward. All
# targets are relative to the hips/body axes, so nothing is hand-keyed.
SWORD_IDLE_CLIPS = ("idle",)
SWORD_SIDE = "Right"                       # the hand that holds the sword
CROUCH = 0.035                             # m the hips sink (knees bend)
BOB = 0.008                                # m up/down, twice per loop
LEAN_DEG = 5.0                             # torso leans forward
STANCE_HALF = 0.06                         # m each foot moves out from rest
FREE_HAND = (0.13, 0.06, 0.09)             # wrist from the hip joint: out, up, forward
FREE_DRIFT = (0.015, 0.02, 0.02)           # m drift of the free hand over a loop
SWORD_HAND = (0.25, -0.02, 0.13)           # wrist from the hip joint: out, up, forward
BLADE_DIR = (0.55, -0.55, 0.6)              # aimed blade direction: out, up, forward (normalized)
WRIST_MAX_DEG = 30.0                       # wrist bend cap; the forearm turns the palm instead
FOREARM_TWIST_SHARE = 0.7                  # palm turn done by the forearm (rest by the hand)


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


def _rotate(pb, rot3):
    """Rotate a pose bone in armature space about its own head."""
    cur = pb.matrix.copy()
    new = (rot3 @ cur.to_3x3()).to_4x4()
    new.translation = cur.translation
    pb.matrix = new
    bpy.context.view_layer.update()


def _two_bone(upper, lower, target, pole):
    """Place lower.tail at target (clamped to reach), bending toward `pole` (a direction)."""
    S = upper.head.copy()
    a, c = upper.length, lower.length
    d = max(min((target - S).length, a + c - 1e-4), abs(a - c) + 1e-4)
    u = (target - S).normalized()
    n = (pole - u * pole.dot(u)).normalized()
    x = (a * a - c * c + d * d) / (2 * d)
    E = S + u * x + n * math.sqrt(max(a * a - x * x, 0.0))
    _aim(upper, E)
    _aim(lower, S + u * d)


def _key_rot(pb, frame):
    path = "rotation_quaternion" if pb.rotation_mode == "QUATERNION" else "rotation_euler"
    pb.keyframe_insert(path, frame=frame, group=pb.name)


def _grip_axes_local(rig, side):
    """Grip axis (handle, toward the index) and palm normal, in Hand bone space."""
    sg = 1.0 if side == "Left" else -1.0
    hand, hd, axis, palm, centre = _grip_frame(rig.data.bones, "mixamorig:%sHand" % side, sg)
    inv = hand.matrix_local.to_3x3().inverted()
    return (inv @ axis).normalized(), (inv @ palm).normalized()


def _grip_edge_local(rig, side):
    """Grip X (wrist -> knuckles, across the handle: a sword's edge, a gun's barrel)
    in Hand bone space."""
    sg = 1.0 if side == "Left" else -1.0
    hand, hd, axis, palm, centre = _grip_frame(rig.data.bones, "mixamorig:%sHand" % side, sg)
    edge = (hd - axis * hd.dot(axis)).normalized()
    return (hand.matrix_local.to_3x3().inverted() @ edge).normalized()


def _frame3(y, x):
    """Orthonormal 3x3 with columns (x', y, z) from a primary y and a hint x."""
    from mathutils import Matrix
    y = y.normalized()
    x = (x - y * x.dot(y)).normalized()
    z = x.cross(y)
    return Matrix((x, y, z)).transposed()


def _natural_wrist(fore, hand, wanted, max_deg=None):
    """Turn `hand` toward the armature-space orientation `wanted`, anatomically:
    the twist about the forearm goes mostly into the forearm (pronation), and the
    wrist's remaining bend is capped at WRIST_MAX_DEG."""
    from mathutils import Quaternion
    rest_rel = fore.bone.matrix_local.to_3x3().inverted() @ hand.bone.matrix_local.to_3x3()
    q = (rest_rel.inverted() @ fore.matrix.to_3x3().normalized().inverted() @ wanted.normalized()).to_quaternion()
    # q = twist @ swing: the twist happens first, up the arm (it goes to the
    # forearm), then the wrist bends. Twist = inverse of the Y-projection of q^-1.
    qi = q.inverted()
    if qi.w * qi.w + qi.y * qi.y < 1e-10:              # exactly a half turn: twist is 180 deg
        twist = Quaternion((0.0, 0.0, 1.0, 0.0))
    else:
        twist = Quaternion((qi.w, 0.0, qi.y, 0.0)).normalized().inverted()
    swing = twist.inverted() @ q
    cap = math.radians(WRIST_MAX_DEG if max_deg is None else max_deg)
    if swing.angle > cap:
        swing = Quaternion(swing.axis, cap)
    t_axis, t_angle = twist.to_axis_angle()
    if t_angle > math.pi:
        t_angle -= 2 * math.pi
    long_axis = (fore.matrix.to_3x3() @ rest_rel @ t_axis).normalized()
    _rotate(fore, Matrix.Rotation(t_angle * FOREARM_TWIST_SHARE, 3, long_axis))
    keep = Quaternion(t_axis, t_angle * (1 - FOREARM_TWIST_SHARE))
    hm = (fore.matrix.to_3x3().normalized() @ rest_rel @ (keep @ swing).to_matrix()).to_4x4()
    hm.translation = hand.matrix.translation
    hand.matrix = hm
    bpy.context.view_layer.update()


def sword_idle(rig, act):
    """Layer the sword-ready stance onto every frame of `act`."""
    from mathutils import Matrix
    scene, b, pbs = bpy.context.scene, rig.data.bones, rig.pose.bones
    up, fwd, left = _body_axes(rig)
    hips_rest = b["mixamorig:Hips"].matrix_local
    to_hips = hips_rest.inverted()
    side_out = {"Left": left, "Right": -left}
    free = "Left" if SWORD_SIDE == "Right" else "Right"
    hipj = {s: b["mixamorig:%sUpLeg" % s].head_local for s in ("Left", "Right")}
    ankle = {s: b["mixamorig:%sFoot" % s].head_local + side_out[s] * STANCE_HALF for s in ("Left", "Right")}

    def at_hip(s, off):
        o = side_out[s]
        return to_hips @ (hipj[s] + o * off[0] + up * off[1] + fwd * off[2])

    free_local = at_hip(free, FREE_HAND)
    sword_local = at_hip(SWORD_SIDE, SWORD_HAND)
    blade = (side_out[SWORD_SIDE] * BLADE_DIR[0] + up * BLADE_DIR[1] + fwd * BLADE_DIR[2]).normalized()
    g_axis, g_palm = _grip_axes_local(rig, SWORD_SIDE)
    grip_local = _frame3(g_axis, g_palm)
    rig.animation_data.action = act
    f0, f1 = int(act.frame_range[0]), int(act.frame_range[1])
    hips = pbs["mixamorig:Hips"]
    spine = pbs["mixamorig:Spine"]
    for f in range(f0, f1 + 1):
        t = (f - f0) / max(1, f1 - f0)
        scene.frame_set(f)
        feet_rot = {s: pbs["mixamorig:%sFoot" % s].matrix.to_3x3().copy() for s in ("Left", "Right")}
        # Sink and bob.
        m = hips.matrix.copy()
        m.translation = m.translation - up * (CROUCH + BOB * 0.5 * (1 - math.cos(4 * math.pi * t)))
        hips.matrix = m
        bpy.context.view_layer.update()
        _rotate(spine, Matrix.Rotation(math.radians(LEAN_DEG), 3, up.cross(fwd).normalized()))
        keyed = [hips, spine]
        # Legs: ankles stay planted, knees bend forward and a little out.
        for s in ("Left", "Right"):
            thigh, shin, foot = (pbs["mixamorig:%s%s" % (s, n)] for n in ("UpLeg", "Leg", "Foot"))
            _two_bone(thigh, shin, ankle[s], fwd + side_out[s] * 0.2)
            fm = feet_rot[s].to_4x4()
            fm.translation = foot.matrix.translation
            foot.matrix = fm
            bpy.context.view_layer.update()
            keyed += [thigh, shin, foot]
        hm = hips.matrix
        hr = hm.to_3x3() @ hips_rest.to_3x3().inverted()           # body turn since rest
        # Free hand: floats at the waist, drifting on a slow loop.
        o = side_out[free]
        drift = (o * FREE_DRIFT[0] * math.sin(2 * math.pi * t) +
                 up * FREE_DRIFT[1] * math.sin(2 * math.pi * t + 1.3) +
                 fwd * FREE_DRIFT[2] * math.cos(2 * math.pi * t))
        arm, fore = (pbs["mixamorig:%s%s" % (free, n)] for n in ("Arm", "ForeArm"))
        _two_bone(arm, fore, hm @ free_local + hr @ drift, hr @ (o - fwd * 0.6))
        keyed += [arm, fore]
        # Sword hand: low and out; the hand turns so the blade points down and out.
        o = side_out[SWORD_SIDE]
        arm, fore, hand = (pbs["mixamorig:%s%s" % (SWORD_SIDE, n)] for n in ("Arm", "ForeArm", "Hand"))
        _two_bone(arm, fore, hm @ sword_local, hr @ (o * 0.6 - fwd))
        want = _frame3(hr @ blade, hr @ -up)                        # blade aimed, palm as near the floor as that allows
        _natural_wrist(fore, hand, want @ grip_local.inverted())
        keyed += [arm, fore, hand]
        for pb in keyed:
            _key_rot(pb, f)
        hips.keyframe_insert("location", frame=f, group=hips.name)
    rig.animation_data.action = None
    print("SWORD_IDLE", act.name, "frames", f0, f1)


# Sword walk (`run`): there is no sprint in this game, the move is a fast walk
# (Moveset's walk@brisk). The sword arm is held out to the side, nearly
# straight and steady, the blade leaning down and outward (palm toward the thigh,
# as a hanging arm does); the free arm keeps
# the walk's swing. Targets ride on the hips so the hand follows the bob.
SWORD_WALK_CLIPS = ("run",)
WALK_LEAN_DEG = 4.0                        # torso leans forward
WALK_SWORD_HAND = (0.22, 0.04, -0.12)      # wrist from the hip joint: out, up, forward
WALK_BLADE_DIR = (0.55, -0.8, 0.25)        # blade: out, up, forward (normalized)
WALK_PALM_DIR = (-1.0, -0.3, 0.0)          # palm faces the thigh (arm hanging, thumb forward)
WALK_SWAY = 0.012                          # m the held hand sways with each step


def sword_walk(rig, act):
    """Hold the sword arm out and steady over every frame of `act`."""
    from mathutils import Matrix
    scene, b, pbs = bpy.context.scene, rig.data.bones, rig.pose.bones
    up, fwd, left = _body_axes(rig)
    hips_rest = b["mixamorig:Hips"].matrix_local
    o = -left if SWORD_SIDE == "Right" else left
    hipj = b["mixamorig:%sUpLeg" % SWORD_SIDE].head_local
    target_local = hips_rest.inverted() @ (hipj + o * WALK_SWORD_HAND[0] + up * WALK_SWORD_HAND[1]
                                           + fwd * WALK_SWORD_HAND[2])
    blade = (o * WALK_BLADE_DIR[0] + up * WALK_BLADE_DIR[1] + fwd * WALK_BLADE_DIR[2]).normalized()
    palm = (o * WALK_PALM_DIR[0] + up * WALK_PALM_DIR[1] + fwd * WALK_PALM_DIR[2]).normalized()
    g_axis, g_palm = _grip_axes_local(rig, SWORD_SIDE)
    grip_local = _frame3(g_axis, g_palm)
    rig.animation_data.action = act
    f0, f1 = int(act.frame_range[0]), int(act.frame_range[1])
    hips, spine = pbs["mixamorig:Hips"], pbs["mixamorig:Spine"]
    arm, fore, hand = (pbs["mixamorig:%s%s" % (SWORD_SIDE, n)] for n in ("Arm", "ForeArm", "Hand"))
    for f in range(f0, f1 + 1):
        t = (f - f0) / max(1, f1 - f0)
        scene.frame_set(f)
        _rotate(spine, Matrix.Rotation(math.radians(WALK_LEAN_DEG), 3, up.cross(fwd).normalized()))
        hm = hips.matrix
        hr = hm.to_3x3() @ hips_rest.to_3x3().inverted()
        sway = hr @ (fwd * WALK_SWAY * math.sin(4 * math.pi * t))   # two steps per loop
        _two_bone(arm, fore, hm @ target_local + sway, hr @ (o * 0.4 - fwd))
        want = _frame3(hr @ blade, hr @ palm)
        _natural_wrist(fore, hand, want @ grip_local.inverted())
        for pb in (spine, arm, fore, hand):
            _key_rot(pb, f)
    rig.animation_data.action = None
    print("SWORD_WALK", act.name, "frames", f0, f1)


# Sword clips, keyframed by hand from the reference footage (camera behind).
# A key is (time s, pose). Pose fields (all optional, missing = READY's):
#   hand  sword wrist from the chest: x toward the sword side, y up, z forward (m)
#   blade direction the blade points (same axes); palm = a hint for the palm normal
#   elbow pole direction for the sword elbow; free = free wrist (x toward the free side)
#   twist deg the torso turns toward the free side (+) or the sword side (-)
#   lean  deg forward; crouch m the hips sink; head = share of the twist the head undoes
#   feet  {"Left"/"Right": (out, up, forward) m from the rest ankle}; air = feet not planted
#   pitch / roll  deg the whole body turns about the chest: somersault (+ = head
#         forward) / sideways (+ = toward the sword side); drop m it is lowered
#   handle  gun clips: where the grip's top (toward the receiver) points; sets the palm
#   two   gun clips: 1 = the free hand holds the pump (two-handed), 0 = free arm
#   arm_idle  1 = the sword arm, hand and fingers keep the idle's own pose (relative
#         to the shoulder), so the grip looks exactly as in the idle
#   idle  1 = the sword idle's own pose (blended per bone), so a clip can start or
#         end exactly on it; the combo hits chain end pose -> start pose (S1_END...)
# Times are in seconds (keyed at the scene's frame rate); the game retimes each clip to its gameplay
# length, so the key on the hit time (ANIMATION_CONTRACT.md) is the contact pose.
READY = {"hand": (0.30, -0.37, 0.12), "blade": (0.55, -0.55, 0.6), "palm": (0, -1, 0),
         "elbow": (0.6, -0.3, -0.8), "free": (0.22, -0.30, 0.10), "twist": 0.0, "lean": 5.0,
         "crouch": 0.035, "head": 0.4, "idle": 0.0, "pitch": 0.0, "roll": 0.0, "drop": 0.0, "arm_idle": 0.0, "handle": (0.0, 0.0, 0.0), "two": 0.0,
         "feet": {"Left": (0.06, 0.0, 0.0), "Right": (0.06, 0.0, 0.0)}}
IDLE = {"idle": 1.0}                        # exactly the sword idle's first frame
LUNGE = {"Left": (0.10, 0.0, 0.16), "Right": (0.10, 0.0, -0.14)}     # left foot forward
WIDE = {"Left": (0.18, 0.0, 0.12), "Right": (0.16, 0.0, -0.16)}
TUCK = {"Left": (0.02, 0.42, 0.22), "Right": (0.04, 0.22, -0.22)}    # air: left knee up
S1_END = {"hand": (-0.36, 0.08, 0.30), "blade": (-0.9, 0.05, -0.3), "palm": (0, -1, 0.2),
          "elbow": (0.2, -0.6, -0.6), "free": (0.30, -0.05, 0.05), "twist": 38, "lean": 12,
          "crouch": 0.09, "feet": LUNGE}
S2_END = {"hand": (0.48, -0.16, 0.18), "blade": (0.9, -0.3, -0.25), "palm": (0, -1, 0),
          "elbow": (0.3, -0.8, -0.4), "free": (0.30, 0.20, 0.20), "twist": -32, "lean": 14,
          "crouch": 0.13, "feet": WIDE}
S3_END = {"hand": (0.10, 0.42, 0.05), "blade": (-0.5, 0.5, -0.7), "palm": (0, 1, 0),
          "elbow": (0.8, 0.4, -0.2), "free": (0.30, -0.15, 0.25), "twist": 12, "lean": 4,
          "crouch": 0.05, "feet": LUNGE}
S4_END = {"hand": (-0.42, -0.18, 0.22), "blade": (-0.9, -0.25, -0.3), "palm": (0, -1, 0.3),
          "elbow": (0.2, -0.8, -0.5), "free": (0.30, 0.25, 0.05), "twist": 40, "lean": 16,
          "crouch": 0.13, "feet": WIDE}
SWORD_CLIPS = {
    # Diagonal cut: raise on the right, cut down across to the left, crouching.
    "slash1": [(0.0, IDLE),
               (0.05, {"hand": (0.26, 0.30, 0.02), "blade": (0.1, 0.8, -0.5), "palm": (-1, 0, 0),
                       "elbow": (0.9, 0.2, -0.3), "twist": -18, "crouch": 0.05, "feet": LUNGE}),
               (0.10, {"hand": (0.02, 0.02, 0.42), "blade": (-0.55, -0.35, 0.75), "palm": (0, -0.3, -1),
                       "elbow": (0.6, -0.6, -0.4), "twist": 18, "lean": 10, "crouch": 0.08, "feet": LUNGE}),
               (0.22, S1_END), (0.45, S1_END)],
    # Horizontal backhand sweep back to the right, deep and wide.
    "slash2": [(0.0, S1_END),
               (0.08, {"hand": (-0.15, 0.0, 0.42), "blade": (-0.5, -0.05, 0.85), "palm": (0, -1, 0),
                       "elbow": (0.3, -0.8, -0.4), "twist": 20, "lean": 12, "crouch": 0.11, "feet": WIDE}),
               (0.15, {"hand": (0.10, -0.06, 0.48), "blade": (0.55, -0.15, 0.8), "palm": (0, -1, 0),
                       "elbow": (0.3, -0.8, -0.4), "twist": -5, "lean": 14, "crouch": 0.13, "feet": WIDE}),
               (0.24, S2_END), (0.30, S2_END)],
    # Rising cut: blade up at the right side, then up and over the head.
    "slash3": [(0.0, S2_END),
               (0.10, {"hand": (0.36, -0.32, 0.20), "blade": (0.1, 1.0, 0.15), "palm": (-1, 0, 0),
                       "elbow": (0.8, -0.5, -0.3), "twist": -20, "lean": 8, "crouch": 0.10, "feet": LUNGE}),
               (0.20, {"hand": (0.26, 0.22, 0.30), "blade": (0.0, 0.75, 0.65), "palm": (-1, 0, 0),
                       "elbow": (0.8, 0.0, -0.4), "twist": -5, "lean": 4, "crouch": 0.07, "feet": LUNGE}),
               (0.32, S3_END), (0.40, S3_END)],
    # Low sweep from the right hip across to the left.
    "slash4": [(0.0, S3_END),
               (0.12, {"hand": (0.26, -0.36, 0.08), "blade": (-0.85, -0.15, 0.5), "palm": (0, 1, 0),
                       "elbow": (0.6, -0.6, -0.5), "twist": -25, "lean": 14, "crouch": 0.12, "feet": WIDE}),
               (0.25, {"hand": (0.0, -0.34, 0.46), "blade": (-0.5, -0.35, 0.8), "palm": (0, -1, 0.2),
                       "elbow": (0.4, -0.8, -0.4), "twist": 10, "lean": 16, "crouch": 0.13, "feet": WIDE}),
               (0.36, S4_END), (0.40, S4_END)],
    # Recovery: sword up overhead, then down to the side.
    "slash_return": [(0.0, S4_END),
                     (0.14, {"hand": (0.06, 0.45, 0.04), "blade": (-0.9, 0.05, -0.35), "palm": (0, 1, 0),
                             "elbow": (0.8, 0.5, -0.2), "free": (0.25, -0.2, 0.1), "twist": 5,
                             "crouch": 0.05}),
                     (0.30, IDLE)],
    # Air slash (from the click): raised, wide horizontal sweep with the torso
    # twisting round to the left and the left knee tucked, a held follow-through
    # with the arms spread, a finishing overhead diagonal, then back to ready.
    "jump_slash": [(0.0, {"hand": (0.26, 0.36, 0.0), "blade": (0.05, 1.0, -0.2),
                          "elbow": (0.9, 0.2, -0.3), "twist": -15, "feet": TUCK, "air": 1}),
                   (0.07, {"hand": (0.34, 0.06, 0.34), "blade": (0.5, 0.05, 0.85),
                           "elbow": (0.8, -0.3, -0.4), "twist": -5, "feet": TUCK, "air": 1}),
                   (0.16, {"hand": (0.06, 0.06, 0.50), "blade": (-0.6, 0.0, 0.8),
                           "elbow": (0.4, -0.7, -0.4), "twist": 35, "feet": TUCK, "air": 1}),
                   # The torso follows the sword round; the hand stays in front of the chest.
                   (0.25, {"hand": (-0.16, 0.10, 0.44), "blade": (-0.95, 0.05, 0.15),
                           "elbow": (0.3, -0.7, -0.3), "free": (0.42, 0.12, -0.10), "twist": 90,
                           "head": 0.3, "feet": TUCK, "air": 1}),
                   (0.46, {"hand": (-0.14, 0.12, 0.42), "blade": (-0.95, 0.1, 0.15),
                           "elbow": (0.3, -0.7, -0.3), "free": (0.42, 0.14, -0.10), "twist": 85,
                           "head": 0.3, "feet": TUCK, "air": 1}),
                   (0.52, {"hand": (0.06, 0.44, 0.16), "blade": (0.45, 0.75, -0.35),
                           "elbow": (0.8, 0.5, -0.2), "twist": 30, "feet": TUCK, "air": 1}),
                   (0.57, {"hand": (0.26, -0.15, 0.36), "blade": (0.5, -0.6, 0.6),
                           "elbow": (0.7, -0.5, -0.4), "twist": 0, "air": 1}),
                   (0.60, {})],
}
AIR_TOE_POINT_DEG = 30.0                    # in the air the toes point past the shin's rest angle
TORSO_RADIUS = 0.15                         # m: body capsule the sword arm stays out of
# Jumps (footage, camera behind): an upright air pose held from take-off to
# landing; one leg hangs nearly straight, the right knee bends with the foot
# kicked up behind. With the sword the arm stays low and out, blade leaning
# down and back; with the shotgun it is held straight up at the right shoulder.
# Clips ending in _gun aim the gun's barrel (grip X) instead of the blade.
GUN_HANDLE = (0.0, 1.0, 0.0)                # grip top (receiver) up: the gun sits upright, level
AIR = {"Left": (0.03, 0.06, 0.06), "Right": (0.05, 0.30, -0.24)}
AIR2 = {"Left": (0.03, 0.02, 0.10), "Right": (0.05, 0.26, -0.20)}
AIR_SWORD = {"arm_idle": 1, "lean": 3, "feet": AIR, "air": 1}   # sword arm held as in the idle
# Gun ready: two hands, held level at the hip, ready to fire: the right fist on
# the grip beside the hip, forearm forward, the barrel straight ahead (a touch
# in), the stock under the right arm, the left hand on the pump from below with
# the elbow tucked down near the body.
GUN_UP = {"hand": (0.17, -0.20, 0.16), "blade": (-0.25, -0.03, 1.0), "handle": GUN_HANDLE,
          "two": 1, "lean": 4}
AIR_GUN = dict(GUN_UP, feet=AIR, air=1)
SWORD_CLIPS.update({
    "jump_up": [(0.0, dict(IDLE, arm_idle=1)), (0.18, AIR_SWORD), (0.36, AIR_SWORD)],
    "fall": [(0.0, AIR_SWORD), (0.3, dict(AIR_SWORD, feet=AIR2)), (0.6, AIR_SWORD)],
    "jump_up_gun": [(0.0, GUN_UP), (0.18, AIR_GUN), (0.36, AIR_GUN)],
    "fall_gun": [(0.0, AIR_GUN), (0.3, dict(AIR_GUN, feet=AIR2, hand=(0.20, 0.13, 0.15))),
                 (0.6, AIR_GUN)],
})
# Gun rolls (0.75 s, footage): forward = dive, tucked somersault, up again;
# back = hop back into a backward roll; sideways = a horizontal dive to that
# side, then over the shoulder. The shotgun stays up along the body. Times and
# drops keep the head clear of the floor while the root stays put.
GUN_GROUND = dict(GUN_UP, crouch=0.06)
TUCKED = {"Left": (0.05, 0.45, 0.25), "Right": (0.05, 0.45, 0.25)}
# Rolling the gun is one-handed: arm reaching ahead in the dive, gun along it,
# then tucked to the chest; the free arm swings out. Both hands again on landing.
DIVE_ARMS = {"hand": (0.10, 0.52, 0.22), "blade": (0.0, 1.0, 0.35), "handle": (0.0, 0.0, -1.0),
             "free": (0.30, 0.30, 0.25), "two": 0}
ROLL_ARMS = {"hand": (0.18, 0.02, 0.26), "blade": (0.0, 1.0, 0.25), "handle": (0.0, 0.0, -1.0),
             "free": (0.20, -0.05, 0.30), "two": 0}


def _roll(axis, sign, dive):
    k = dict(ROLL_ARMS, air=1)
    a = "pitch" if axis == "pitch" else "roll"
    return [(0.0, GUN_GROUND),
            (0.10, dict(dict(k, **DIVE_ARMS), **dive)),
            (0.25, dict(k, feet=TUCKED, drop=0.62, **{a: sign * 110})),
            (0.40, dict(k, feet=TUCKED, drop=0.58, **{a: sign * 215})),
            (0.55, dict(k, feet=TUCKED, drop=0.40, **{a: sign * 310})),
            (0.65, dict(GUN_GROUND, crouch=0.14, **{a: sign * 360})),
            (0.75, dict(GUN_UP, **{a: sign * 360}))]   # 360 = upright: no unwinding


SWORD_CLIPS.update({
    "roll_forward": _roll("pitch", 1, {"pitch": 35, "drop": 0.15, "lean": 8,
                                       "feet": {"Left": (0.04, 0.12, -0.28), "Right": (0.04, 0.22, -0.36)}}),
    "roll_back": _roll("pitch", -1, {"pitch": -20, "drop": 0.2,
                                     "feet": {"Left": (0.06, 0.32, 0.26), "Right": (0.06, 0.30, 0.22)}}),
    "roll_right": _roll("roll", 1, {"roll": 45, "drop": 0.2,
                                    "feet": {"Left": (0.32, 0.25, 0.0), "Right": (0.02, 0.02, 0.0)}}),
    "roll_left": _roll("roll", -1, {"roll": -45, "drop": 0.2,
                                    "feet": {"Right": (0.32, 0.25, 0.0), "Left": (0.02, 0.02, 0.0)}}),
})
SLASH_WRIST_MAX_DEG = 45.0                  # sharper wrist than the idle's for cuts


def _smooth(a, b, k):
    k = k * k * (3 - 2 * k)
    if isinstance(a, dict):
        return {n: _smooth(a[n], b[n], k) for n in a}
    if isinstance(a, (tuple, list)):
        return tuple(x + (y - x) * k for x, y in zip(a, b))
    return a + (b - a) * k


def _pose_at(keys, t):
    full = [(kt, dict(READY, **kp)) for kt, kp in keys]
    for (t0, p0), (t1, p1) in zip(full, full[1:]):
        if t <= t1:
            k = 0.0 if t1 <= t0 else max(0.0, min(1.0, (t - t0) / (t1 - t0)))
            out = {n: _smooth(p0[n], p1[n], k) for n in READY}
            out["air"] = _smooth(p0.get("air", 0), p1.get("air", 0), k)
            return out
    p = full[-1][1]
    return dict(p, air=p.get("air", 0))


def _seg_dist(p, a, b):
    ab = b - a
    k = max(0.0, min(1.0, (p - a).dot(ab) / max(ab.length_squared, 1e-9)))
    return (p - (a + ab * k)).length


def _blade_pole(upper, lower, target, blade, hint, torso=None, gun=False):
    """Elbow pole for a sword arm: of the elbow positions that reach `target`, the
    one whose forearm is most nearly at right angles to the blade (a fist holds the
    blade across the forearm), leaning toward `hint`. A gun barrel runs along the
    forearm instead (`gun`)."""
    S = upper.head.copy()
    a, c = upper.length, lower.length
    d = max(min((target - S).length, a + c - 1e-4), abs(a - c) + 1e-4)
    u = (target - S).normalized()
    x = (a * a - c * c + d * d) / (2 * d)
    r = math.sqrt(max(a * a - x * x, 0.0))
    e1 = (hint - u * hint.dot(u)).normalized()
    e2 = u.cross(e1)
    best, pole = None, e1
    for i in range(72):
        ang = 2 * math.pi * i / 72
        n = e1 * math.cos(ang) + e2 * math.sin(ang)
        E = S + u * x + n * r
        fore = (S + u * d - E).normalized()
        fit = (1 - fore.dot(blade)) if gun else abs(fore.dot(blade))
        score = fit + 0.35 * (1 - math.cos(ang))
        if torso:                                       # elbow / forearm inside the body
            ta, tb, rad = torso
            for q in (E, (E + S + u * d) * 0.5):
                score += 4.0 * max(0.0, rad - _seg_dist(q, ta, tb)) / rad
        if best is None or score < best:
            best, pole = score, n
    return pole


def _is_gun_clip(name):
    return name.endswith("_gun") or name.startswith("roll_")


def _blade_hand(fore, hand, g_axis, blade):
    """Hand orientation (armature space) that points the grip axis along `blade`
    with the least wrist bend: turn about the forearm first, then bend. With the
    forearm and blade fixed the palm follows; a palm hint would only fight it."""
    rest_rel = fore.bone.matrix_local.to_3x3().inverted() @ hand.bone.matrix_local.to_3x3()
    h = fore.matrix.to_3x3() @ rest_rel                 # hand straight on the forearm
    f = (fore.tail - fore.head).normalized()
    g = (h @ g_axis).normalized()
    gp, bp = g - f * g.dot(f), blade - f * blade.dot(f)
    if gp.length > 1e-4 and bp.length > 1e-4:
        ang = gp.angle(bp)
        if gp.cross(bp).dot(f) < 0:
            ang = -ang
        h = Matrix.Rotation(ang, 3, f) @ h
        g = (h @ g_axis).normalized()
    return g.rotation_difference(blade.normalized()).to_matrix() @ h


def _aim_hand(fore, hand, a_local, a_dir, b_local, b_hint):
    """Hand orientation (armature space) putting the bone-local axis `a_local` on
    `a_dir` and `b_local` as near `b_hint` as that allows (a full aim: barrel, then
    the handle, which sets the palm)."""
    def frame(a, b):
        a = a.normalized()
        b = (b - a * b.dot(a)).normalized()
        return Matrix((a, b, a.cross(b))).transposed()
    rest = hand.bone.matrix_local.to_3x3()
    L = frame(rest @ a_local, rest @ b_local)          # in rest armature space
    return frame(a_dir, b_hint) @ L.inverted() @ rest


def _get_q(pb):
    return pb.matrix_basis.to_quaternion()


def _set_q(pb, q):
    """Set a bone's local rotation in whatever rotation mode it uses (the fist's
    finger keys are Euler: switching modes would drop them and open the hands)."""
    if pb.rotation_mode == "QUATERNION":
        pb.rotation_quaternion = q
    elif pb.rotation_mode == "AXIS_ANGLE":
        ax, ang = q.to_axis_angle()
        pb.rotation_axis_angle = (ang, ax.x, ax.y, ax.z)
    else:
        pb.rotation_euler = q.to_euler(pb.rotation_mode)


_POLE_CACHE = {}                            # arm -> last best elbow step (frames run in order)
GUN_WRIST_MAX_DEG = 70.0                    # a gun grip bends the wrist back further than a cut


def _arm_pose(arm, fore, hand, target, want, torso, steps=24, max_deg=GUN_WRIST_MAX_DEG,
              elbow=None, elbow_w=0.0):
    """Place an arm: wrist at `target`, hand as near the armature-space orientation
    `want` as the capped wrist allows. Elbows around the shoulder-wrist axis are
    tried from rest (no twist left over from the clip below) and the best kept,
    with the elbow out of the body; `elbow` (a direction, weight `elbow_w`) says
    where the elbow should rather point. Returns the remaining hand error (rad)."""
    from mathutils import Quaternion
    sh = arm.head.copy()
    ax = (target - sh).normalized()
    ref = Vector((0, 0, 1)) if abs(ax.z) < 0.9 else Vector((1, 0, 0))
    u = ax.cross(ref).normalized()
    v = ax.cross(u)
    wq = want.to_quaternion()
    best = None
    last = _POLE_CACHE.get(arm.name)
    tries = (list(range(0, steps, 3)) + ([(last + d) % steps for d in range(-3, 4)] if last is not None else []))
    tries = sorted(set(tries)) + [None]
    for i in tries:
        if i is None:
            pole = best[1]
            _POLE_CACHE[arm.name] = best[2]
        else:
            ang = 2 * math.pi * i / steps
            pole = u * math.cos(ang) + v * math.sin(ang)
        for pb in (arm, fore, hand):
            _set_q(pb, Quaternion())
            pb.scale = (1.0, 1.0, 1.0)
        bpy.context.view_layer.update()
        _two_bone(arm, fore, target, pole)
        _natural_wrist(fore, hand, want, max_deg)
        if i is None:
            return best[0]
        err = hand.matrix.to_3x3().normalized().to_quaternion().rotation_difference(wq).angle
        clear = _seg_dist(fore.head, torso[0], torso[1]) - torso[2]
        err += max(0.0, 0.05 - clear) * 40
        if elbow is not None:
            mid = (arm.head + fore.tail) * 0.5
            err += elbow_w * (1.0 - (fore.head - mid).normalized().dot(elbow))
        if best is None or err < best[0]:
            best = (err, pole, i)


def _gun_arm(arm, fore, hand, target, barrel, handle, g_edge, g_axis, torso):
    """Gun hand: wrist at `target`, barrel (grip X) along `barrel`, the grip's
    top (grip Y, toward the receiver) toward `handle`."""
    _arm_pose(arm, fore, hand, target, _aim_hand(fore, hand, g_edge, barrel, g_axis, handle), torso)


# Two-handed gun: the free hand closes on the pump. Its place on the gun, in the
# grip frame (X = barrel, Y = up the grip to the receiver, from the grip centre),
# matches assets/models/shotgun.sculta.
GUN_PUMP = (0.25, 0.076, 0.0)


def _grip_world(rig, hand, side):
    """(centre, barrel X, receiver Y) of `side`'s grip for the hand's current pose."""
    sg = 1.0 if side == "Left" else -1.0
    hb, hd, axis, palm, centre = _grip_frame(rig.data.bones, "mixamorig:%sHand" % side, sg)
    edge = (hd - axis * hd.dot(axis)).normalized()
    m = hand.matrix @ hb.matrix_local.inverted()           # rest armature -> posed
    r = m.to_3x3().normalized()
    return m @ centre, (r @ edge).normalized(), (r @ axis).normalized()


def _free_on_pump(rig, pbs, torso, o, w):
    """Blend the free arm (weight w) onto the gun's pump: the free fist's own grip
    axis along the barrel (index toward the muzzle), the palm on the pump from the
    near side."""
    if w <= 1e-4:
        return
    free = "Left" if SWORD_SIDE == "Right" else "Right"
    g_hand = pbs["mixamorig:%sHand" % SWORD_SIDE]
    c, gx, gy = _grip_world(rig, g_hand, SWORD_SIDE)
    pump = c + gx * GUN_PUMP[0] + gy * GUN_PUMP[1]
    arm, fore, hand = (pbs["mixamorig:%s%s" % (free, x)] for x in ("Arm", "ForeArm", "Hand"))
    keep = {pb.name: _get_q(pb) for pb in (arm, fore, hand)}
    la, lp = _grip_axes_local(rig, free)
    want = _aim_hand(fore, hand, la, gx, lp, gy)          # palm up under the pump
    sg = 1.0 if free == "Left" else -1.0
    hb, _, _, _, centre = _grip_frame(rig.data.bones, "mixamorig:%sHand" % free, sg)
    c_local = hb.matrix_local.to_3x3().inverted() @ (centre - hb.head_local)
    tuck = (Vector((0, 0, -1)) + o * 0.5).normalized()      # elbow down and in, close to the body
    _arm_pose(arm, fore, hand, pump - want @ c_local, want, torso, elbow=tuck, elbow_w=1.5)
    if w < 1.0 - 1e-4:
        for pb in (arm, fore, hand):
            _set_q(pb, keep[pb.name].slerp(_get_q(pb), w))
        bpy.context.view_layer.update()


def sword_clips(rig, idle_act):
    """Make SWORD_CLIPS as new actions, on top of the first frame of `idle_act`
    (fists and fingers come from there). Every bone is keyed every frame."""
    from mathutils import Matrix, Quaternion
    scene, b, pbs = bpy.context.scene, rig.data.bones, rig.pose.bones
    up, fwd, left = _body_axes(rig)
    o = -left if SWORD_SIDE == "Right" else left                  # sword side
    free = "Left" if SWORD_SIDE == "Right" else "Right"
    side_out = {"Left": left, "Right": -left}
    sgn = 1.0 if up.dot(fwd.cross(left)) > 0 else -1.0             # + angle turns fwd toward left
    g_axis, g_palm = _grip_axes_local(rig, SWORD_SIDE)
    g_edge = _grip_edge_local(rig, SWORD_SIDE)
    rest_ankle = {sd: b["mixamorig:%sFoot" % sd].head_local for sd in ("Left", "Right")}
    rig.animation_data.action = idle_act
    scene.frame_set(int(idle_act.frame_range[0]))
    base = {pb.name: (_get_q(pb), pb.location.copy()) for pb in pbs}
    spines = [pbs["mixamorig:%s" % n] for n in ("Spine", "Spine1", "Spine2")]
    hips = pbs["mixamorig:Hips"]
    pivot = b["mixamorig:Spine1"].head_local.copy()           # whole-body spins turn about the chest
    sword_arm = pbs["mixamorig:%sArm" % SWORD_SIDE]
    arm_chain = [sword_arm] + [c for c in sword_arm.children_recursive if c.name.startswith("mixamorig:")]
    fps = scene.render.fps / scene.render.fps_base             # glTF times = frame / scene fps
    made, snap, last = [], {}, {}
    for name, keys in SWORD_CLIPS.items():
        _POLE_CACHE.clear()
        act = bpy.data.actions.new(name)
        act.use_fake_user = True
        rig.animation_data.action = act
        n = int(round(keys[-1][0] * fps))
        for f in range(n + 1):
            P = _pose_at(keys, keys[-1][0] if f == n else f / fps)   # last frame = last key exactly
            for pb in pbs:
                _set_q(pb, base[pb.name][0].copy())
                pb.location = base[pb.name][1].copy()
                pb.scale = (1.0, 1.0, 1.0)
            bpy.context.view_layer.update()
            feet_rot = {sd: pbs["mixamorig:%sFoot" % sd].matrix.to_3x3().copy() for sd in ("Left", "Right")}
            ground = 1.0 - P["air"]
            # Whole body: somersault (pitch, + = head forward) and sideways roll
            # (+ = toward the sword side) about the chest, lowered by drop.
            R = (Matrix.Rotation(math.radians(P["pitch"]), 3, up.cross(fwd).normalized()) @
                 Matrix.Rotation(math.radians(P["roll"]), 3, up.cross(o).normalized()))
            lift = -up * (P["crouch"] * ground + P["drop"])
            M = (Matrix.Translation(lift + pivot) @ R.to_4x4() @ Matrix.Translation(-pivot))
            hips.matrix = M @ hips.matrix
            bpy.context.view_layer.update()
            up_, fwd_ = R @ up, R @ fwd                         # body axes after the spin
            so_ = {sd: R @ v for sd, v in side_out.items()}
            o_ = R @ o
            tw = Matrix.Rotation(sgn * math.radians(P["twist"]), 3, up_)
            side_axis = up_.cross(fwd_).normalized()
            for sp in spines:
                _rotate(sp, Matrix.Rotation(sgn * math.radians(P["twist"]) / 3, 3, up_))
            _rotate(spines[0], Matrix.Rotation(math.radians(P["lean"]), 3, tw @ side_axis))
            _rotate(pbs["mixamorig:Neck"], Matrix.Rotation(-sgn * math.radians(P["twist"]) * P["head"], 3, up_))
            # Legs: feet planted (ground) or placed in the body's frame (air).
            for sd in ("Left", "Right"):
                thigh, shin, foot = (pbs["mixamorig:%s%s" % (sd, x)] for x in ("UpLeg", "Leg", "Foot"))
                fo = P["feet"][sd]
                tgt = rest_ankle[sd] + side_out[sd] * fo[0] + up * fo[1] + fwd * fo[2]
                if P["air"] > 0:
                    tgt = M @ tgt
                _two_bone(thigh, shin, tgt, fwd_ + so_[sd] * 0.2)
                g3 = R @ feet_rot[sd]                     # standing: the idle's foot, flat
                if P["air"] > 0:                          # air: the foot follows the shin, toe pointed
                    _set_q(foot, Quaternion())
                    bpy.context.view_layer.update()
                    toe = (foot.tail - foot.head).normalized()
                    axis = toe.cross((shin.tail - shin.head).normalized())
                    if axis.length > 1e-6:
                        _rotate(foot, Matrix.Rotation(math.radians(AIR_TOE_POINT_DEG), 3, axis.normalized()))
                    a3 = foot.matrix.to_3x3().normalized()
                    g3 = g3.to_quaternion().slerp(a3.to_quaternion(), P["air"]).to_matrix()
                fm = g3.to_4x4()
                fm.translation = foot.matrix.translation
                foot.matrix = fm
                bpy.context.view_layer.update()
            chest = pbs["mixamorig:Spine2"].head.copy()

            def place(v, out):
                return chest + tw @ (R @ (out * v[0] + up * v[1] + fwd * v[2]))

            def dirn(v, out):
                return (tw @ (R @ (out * v[0] + up * v[1] + fwd * v[2]))).normalized()

            fo_ = side_out[free]
            arm, fore = (pbs["mixamorig:%s%s" % (free, x)] for x in ("Arm", "ForeArm"))
            _two_bone(arm, fore, place(P["free"], fo_), tw @ (R @ (fo_ * 0.5 - up * 0.5 - fwd * 0.5)))
            arm, fore, hand = (pbs["mixamorig:%s%s" % (SWORD_SIDE, x)] for x in ("Arm", "ForeArm", "Hand"))
            target = place(P["hand"], o)
            torso = (pbs["mixamorig:Hips"].head.copy(), pbs["mixamorig:Neck"].head.copy(), TORSO_RADIUS)
            dist = _seg_dist(target, torso[0], torso[1])
            if dist < TORSO_RADIUS + 0.04:                  # keep the wrist out of the body
                axis = (torso[1] - torso[0]).normalized()
                rel = target - torso[0]
                radial = (rel - axis * rel.dot(axis)).normalized()
                target = target + radial * (TORSO_RADIUS + 0.04 - dist)
            aim_axis = g_edge if _is_gun_clip(name) else g_axis   # gun barrel or sword blade
            if _is_gun_clip(name) and Vector(P["handle"]).length > 0.1:
                _gun_arm(arm, fore, hand, target, dirn(P["blade"], o), dirn(P["handle"], o),
                         g_edge, g_axis, torso)
            else:
                _two_bone(arm, fore, target,
                          _blade_pole(arm, fore, target, dirn(P["blade"], o), dirn(P["elbow"], o), torso,
                                      gun=_is_gun_clip(name)))
                _natural_wrist(fore, hand, _blade_hand(fore, hand, aim_axis, dirn(P["blade"], o)),
                               SLASH_WRIST_MAX_DEG)
            if _is_gun_clip(name):
                _free_on_pump(rig, pbs, torso, R @ o, P["two"])
                if os.environ.get("SWORD_DIAG") and P["two"] > 0.99 and any(abs(f / fps - kt) < 0.5 / fps for kt, _ in keys):
                    _gun_diag(rig, pbs, "%s t=%.2f" % (name, f / fps), dirn(P["blade"], o), dirn(P["handle"], o))
            if os.environ.get("SWORD_DIAG") and any(abs(f / fps - kt) < 0.5 / fps for kt, _ in keys):
                got = (hand.matrix.to_3x3() @ hand.bone.matrix_local.to_3x3().inverted() @
                       hand.bone.matrix_local.to_3x3() @ aim_axis).normalized()
                cf = pbs["mixamorig:Spine2"].matrix.to_3x3() @ b["mixamorig:Spine2"].matrix_local.to_3x3().inverted() @ fwd
                print("DIAG %s t=%.2f blade_err=%.0f chest_turn=%.0f (want %.0f)" % (
                    name, f / fps, math.degrees(got.angle(dirn(P["blade"], o))),
                    math.degrees(math.atan2(cf.dot(left), cf.dot(fwd))), P["twist"]))
            if P["idle"] > 1e-4:                            # blend toward the idle's own pose
                for pb in pbs:
                    q0, l0 = base[pb.name]
                    _set_q(pb, _get_q(pb).slerp(q0, P["idle"]))
                    pb.location = pb.location.lerp(l0, P["idle"])
                bpy.context.view_layer.update()
            if P["arm_idle"] > 1e-4:                        # sword arm as in the idle
                for pb in arm_chain:
                    _set_q(pb, _get_q(pb).slerp(base[pb.name][0], P["arm_idle"]))
                bpy.context.view_layer.update()
            if os.environ.get("SWORD_DIAG") and any(abs(f / fps - kt) < 0.5 / fps for kt, _ in keys):
                w, e = fore.tail, fore.head
                print("DIAG %s t=%.2f torso_clear wrist=%.3f elbow=%.3f forearm=%.3f" % (
                    name, f / fps, _seg_dist(w, *torso[:2]) - TORSO_RADIUS,
                    _seg_dist(e, *torso[:2]) - TORSO_RADIUS, _seg_dist((w + e) * 0.5, *torso[:2]) - TORSO_RADIUS))
            for pb in pbs:
                _key_rot(pb, f)
            hips.keyframe_insert("location", frame=f, group=hips.name)
            snap[(name, f)] = [_get_q(pb) for pb in pbs]
        made.append(act)
        last[name] = n
        print("SWORD_CLIP", name, "frames", n + 1)
    # Joins must be seamless: idle -> slash1, slash N end -> slash N+1 start, return -> idle.
    def gap(qa, qb):
        return max(math.degrees(a.rotation_difference(b).angle) for a, b in zip(qa, qb))
    idle_q = [base[pb.name][0] for pb in pbs]
    joins = [("idle>slash1", idle_q, snap[("slash1", 0)]),
             ("slash_return>idle", snap[("slash_return", last["slash_return"])], idle_q)]
    for i in (1, 2, 3):
        a, b = "slash%d" % i, "slash%d" % (i + 1)
        joins.append(("%s>%s" % (a, b), snap[(a, last[a])], snap[(b, 0)]))
    for label, qa, qb in joins:
        print("SWORD_JOIN %s max bone gap %.2f deg" % (label, gap(qa, qb)))
    rig.animation_data.action = None
    return made


# Gun idle / run (footage): GUN_UP's two-handed hold, the same standing and
# running; legs and bob come from the sword idle / walk.
GUN_OVERLAY = {"idle_gun": "idle", "run_gun": "run"}


def _gun_diag(rig, pbs, name, barrel, handle):
    """Print how well the gun hand and the pump hand landed."""
    free = "Left" if SWORD_SIDE == "Right" else "Right"
    c, gx, gy = _grip_world(rig, pbs["mixamorig:%sHand" % SWORD_SIDE], SWORD_SIDE)
    pump = c + gx * GUN_PUMP[0] + gy * GUN_PUMP[1]
    lc, lx, ly = _grip_world(rig, pbs["mixamorig:%sHand" % free], free)
    print("GUN_DIAG %s barrel_err=%.0f handle_err=%.0f pump_gap=%.3f pump_axis_err=%.0f" % (
        name, math.degrees(gx.angle(barrel)), math.degrees(gy.angle(handle.normalized())),
        (lc - pump).length, math.degrees(ly.angle(gx))))


def gun_overlay(rig, src, name):
    """Copy `src` as `name` and hold the gun up in the sword hand on every frame."""
    scene, b, pbs = bpy.context.scene, rig.data.bones, rig.pose.bones
    up, fwd, left = _body_axes(rig)
    o = -left if SWORD_SIDE == "Right" else left
    g_edge = _grip_edge_local(rig, SWORD_SIDE)
    g_axis, _ = _grip_axes_local(rig, SWORD_SIDE)
    hips_rest = b["mixamorig:Hips"].matrix_local
    act = src.copy()
    act.name = name
    act.use_fake_user = True
    rig.animation_data.action = act
    hips = pbs["mixamorig:Hips"]
    arm, fore, hand = (pbs["mixamorig:%s%s" % (SWORD_SIDE, x)] for x in ("Arm", "ForeArm", "Hand"))
    free = "Left" if SWORD_SIDE == "Right" else "Right"
    free_arm = tuple(pbs["mixamorig:%s%s" % (free, x)] for x in ("Arm", "ForeArm", "Hand"))
    f0, f1 = int(act.frame_range[0]), int(act.frame_range[1])
    _POLE_CACHE.clear()
    for f in range(f0, f1 + 1):
        scene.frame_set(f)
        hr = hips.matrix.to_3x3() @ hips_rest.to_3x3().inverted()
        chest = pbs["mixamorig:Spine2"].head.copy()
        def body(v):
            return hr @ (o * v[0] + up * v[1] + fwd * v[2])
        target = chest + body(GUN_UP["hand"])
        barrel = body(GUN_UP["blade"]).normalized()
        handle = body(GUN_UP["handle"])
        torso = (hips.head.copy(), pbs["mixamorig:Neck"].head.copy(), TORSO_RADIUS)
        _gun_arm(arm, fore, hand, target, barrel, handle, g_edge, g_axis, torso)
        _free_on_pump(rig, pbs, torso, hr @ o, 1.0)
        if f == f0:
            _gun_diag(rig, pbs, name, barrel, handle)
        for pb in (arm, fore, hand) + free_arm:
            _key_rot(pb, f)
    rig.animation_data.action = None
    print("GUN_OVERLAY", name, "from", src.name, "frames", f0, f1)
    return act


def add_grip_bones(rig):
    """Non-deforming bone per hand at the handle centre: Y along the handle (toward
    the index finger = blade side), X along the fingers (edge side). Weapons attach
    here with their handle on +Y."""
    frames = {side: _grip_frame(rig.data.bones, "mixamorig:%sHand" % side, sg)
              for side, sg in (("Left", 1.0), ("Right", -1.0))}
    bpy.context.view_layer.objects.active = rig
    select_only([rig])
    bpy.ops.object.mode_set(mode="EDIT")
    eb = rig.data.edit_bones
    for side, frame in frames.items():
        if not frame:
            continue
        hand, hd, axis, palm, centre = frame
        edge = (hd - axis * hd.dot(axis)).normalized()
        bone = eb.new("mixamorig:%sHandGrip" % side)
        bone.head = centre
        bone.tail = centre + axis * 0.08
        bone.align_roll(edge.cross(axis))                          # bone Z = X x Y with X = edge
        bone.parent = eb["mixamorig:%sHand" % side]
        bone.use_deform = False
    bpy.ops.object.mode_set(mode="OBJECT")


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
        if act.name in SWORD_IDLE_CLIPS:
            sword_idle(rig, act)
        if act.name in THUMB_UP_CLIPS:
            thumb_up_fists(rig, act)
        if act.name in SWORD_WALK_CLIPS:
            sword_walk(rig, act)
    idle = next((a for a in keep if a.name in SWORD_IDLE_CLIPS), None)
    if idle is not None:
        keep.update(sword_clips(rig, idle))
    by_name = {a.name: a for a in keep}
    for name, src in GUN_OVERLAY.items():
        if src in by_name:
            keep.add(gun_overlay(rig, by_name[src], name))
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


# Look: optional "look" block in the preset (MPFB ignores it). Edits copies of
# the textures (and trims clothes), so presets without it build exactly as before.
#   "recolor": {"Hair": [[dark rgb], [light rgb]], "female_sportsuit01": [...]}
#       key = layer type or part of an object's name; the texture's brightness is
#       remapped dark -> light (keeps strands, folds)
#   "recolor_saturated_only": ["Eyes"]  only coloured pixels (iris), weighted by saturation
#   "skin_tint": [r, g, b]       multiplies the body's skin texture
#   "freckles": [{"count": n, "seed": s, "color": [r, g, b], "radius_px": [a, b],
#                 "opacity": o, "regions": {bone: share}, "facing": f}, ...]
#       dots on body faces whose dominant bone is a region bone and that face
#       forward at least `facing` (-1 = all round); several specs layer (moles)
#   "decals": [{"image": png, "bone": b, "t": 0..1 along the bone, "toward":
#               front|back|out|in, "up": bone|world, "rotate_deg": r,
#               "size": [w, h] m, "offset": [out, up, fwd] m, "opacity": o}, ...]
#       projects a PNG (tattoo) onto the skin from that side of the bone
#   "trim": {"female_casualsuit01": {TANK overrides}}  cut a shirt into a strappy
#       scoop-neck tank top (see TANK)
#   "alpha_clip": ["Eyebrows", ...]  hard-edged alpha instead of blending, so the
#       engine's transparency sorting can't wash a brow out
#   "alpha_boost": k             scales the alpha of recolored clipped layers (fuller brows)
FRECKLE_REGIONS = {"mixamorig:Head": 0.55, "mixamorig:Neck": 0.2, "mixamorig:Spine2": 0.25}


def _diffuse_nodes(obj):
    """(material, image node) pairs that feed the base colour."""
    out = []
    for slot in obj.material_slots:
        mat = slot.material
        if not mat or not mat.use_nodes:
            continue
        imgs = [n for n in mat.node_tree.nodes if n.type == "TEX_IMAGE" and n.image]
        pick = [n for n in imgs if "diffuse" in (n.image.name + n.name + n.label).lower()] or imgs[:1]
        out += [(mat, n) for n in pick]
    return out


def _pixels(img):
    import numpy as np
    a = np.empty(img.size[0] * img.size[1] * 4, dtype=np.float32)
    img.pixels.foreach_get(a)
    return a.reshape(img.size[1], img.size[0], 4)


def _store(node, arr, name):
    img = node.image.copy()
    img.name = name
    img.pixels.foreach_set(arr.ravel())
    img.pack()
    node.image = img


def _dominant_bones(obj):
    """Per polygon: the vertex group with the largest summed weight."""
    groups = {g.index: g.name for g in obj.vertex_groups}
    me = obj.data
    out = []
    for poly in me.polygons:
        w = {}
        for vi in poly.vertices:
            for g in me.vertices[vi].groups:
                n = groups.get(g.group)
                w[n] = w.get(n, 0.0) + g.weight
        out.append(max(w, key=w.get) if w else None)
    return out


def _freckle_uvs(body, rig, spec):
    """Random UV points over the faces of the spec's regions."""
    import random
    rnd = random.Random(spec.get("seed", 1))
    up, fwd, _ = _body_axes(rig)
    regions = spec.get("regions", FRECKLE_REGIONS)
    facing = spec.get("facing", 0.35)
    me = body.data
    uv = me.uv_layers.active.data
    head_z = rig.data.bones["mixamorig:Head"].head_local.z
    picks = {name: [] for name in regions}
    for poly, top in zip(me.polygons, _dominant_bones(body)):
        if top not in picks or poly.normal.dot(fwd) < facing:
            continue
        if top == "mixamorig:Head" and poly.center.z > head_z + 0.12:   # forehead/hairline: keep it sparse
            continue
        picks[top].append(poly)
    pts = []
    for name, share in regions.items():
        polys = picks[name]
        if not polys:
            continue
        areas = [p.area for p in polys]
        for _ in range(int(spec.get("count", 150) * share)):
            p = rnd.choices(polys, weights=areas)[0]
            li = list(p.loop_indices)
            a, b = rnd.random(), rnd.random()
            if a + b > 1:
                a, b = 1 - a, 1 - b
            u0, u1, u2 = uv[li[0]].uv, uv[li[1]].uv, uv[li[2]].uv
            pts.append((u0 + (u1 - u0) * a + (u2 - u0) * b, rnd.random()))
    return pts


def _paint_freckles(px, body, rig, spec):
    import numpy as np
    H, W = px.shape[:2]
    col = np.array(spec.get("color", (0.35, 0.22, 0.15)), dtype=np.float32)
    r0, r1 = spec.get("radius_px", (2.0, 4.5))
    op = spec.get("opacity", 0.6)
    pts = _freckle_uvs(body, rig, spec)
    for uvp, k in pts:
        cx, cy = uvp.x * W, uvp.y * H
        r = r0 + (r1 - r0) * k * k                  # mostly small, a few bigger
        x0, x1 = int(max(cx - 2 * r, 0)), int(min(cx + 2 * r + 1, W))
        y0, y1 = int(max(cy - 2 * r, 0)), int(min(cy + 2 * r + 1, H))
        yy, xx = np.mgrid[y0:y1, x0:x1]
        a = op * (0.6 + 0.4 * k) * np.exp(-((xx - cx) ** 2 + (yy - cy) ** 2) / (2 * (r * 0.6) ** 2))
        px[y0:y1, x0:x1, :3] = px[y0:y1, x0:x1, :3] * (1 - a[..., None]) + col * a[..., None]
    return len(pts)


def _decal_frame(rig, spec):
    """Centre, right, up and toward-projector unit vectors (armature space)."""
    up_w, fwd, left = _body_axes(rig)
    bone = rig.data.bones[spec["bone"]]
    axis = (bone.tail_local - bone.head_local).normalized()
    centre = bone.head_local + (bone.tail_local - bone.head_local) * spec.get("t", 0.5)
    out = left if spec["bone"].startswith("mixamorig:Left") else -left
    off = spec.get("offset", (0, 0, 0))
    centre = centre + out * off[0] + up_w * off[1] + fwd * off[2]
    toward = {"front": fwd, "back": -fwd, "out": out, "in": -out}[spec.get("toward", "front")]
    up = -axis if spec.get("up", "bone") == "bone" else up_w
    toward = (toward - up * toward.dot(up)).normalized()
    right = up.cross(toward).normalized()
    ang = math.radians(spec.get("rotate_deg", 0.0))
    right, up = right * math.cos(ang) + up * math.sin(ang), up * math.cos(ang) - right * math.sin(ang)
    return centre, right, up, toward


def _paint_decal(px, body, rig, spec, base_dir):
    """Project a PNG onto the skin texture: rasterize each facing triangle in UV
    space and look the decal up at the texel's 3D position."""
    import numpy as np
    path = spec["image"] if os.path.isabs(spec["image"]) else os.path.join(base_dir, spec["image"])
    img = bpy.data.images.load(path, check_existing=True)
    img.colorspace_settings.name = "sRGB"
    dec = _pixels(img)                                # bottom row first, like v
    bpy.data.images.remove(img)
    dh, dw = dec.shape[:2]
    H, W = px.shape[:2]
    centre, right, up, toward = _decal_frame(rig, spec)
    sw, sh = spec["size"]
    op = spec.get("opacity", 0.85)
    to_arm = rig.matrix_world.inverted() @ body.matrix_world
    me = body.data
    uv = me.uv_layers.active.data
    co = [to_arm @ v.co for v in me.vertices]
    nrm = to_arm.to_3x3()
    painted = 0
    for poly in me.polygons:
        if (nrm @ poly.normal).normalized().dot(toward) < 0.1:
            continue
        vs = [co[i] for i in poly.vertices]
        loc = [((p - centre).dot(right) / sw + 0.5, (p - centre).dot(up) / sh + 0.5, (p - centre).dot(toward)) for p in vs]
        if all(l[0] < 0 for l in loc) or all(l[0] > 1 for l in loc) or all(l[1] < 0 for l in loc) or all(l[1] > 1 for l in loc):
            continue
        if max(l[2] for l in loc) < -0.01:            # the far side of the limb
            continue
        li = list(poly.loop_indices)
        for k in range(1, len(li) - 1):
            tri = (0, k, k + 1)
            uvs = np.array([[uv[li[j]].uv.x * W, uv[li[j]].uv.y * H] for j in tri])
            dl = np.array([[loc[j][0], loc[j][1]] for j in tri])
            x0, y0 = np.floor(uvs.min(0)).astype(int)
            x1, y1 = np.ceil(uvs.max(0)).astype(int)
            x0, y0, x1, y1 = max(x0, 0), max(y0, 0), min(x1, W - 1), min(y1, H - 1)
            if x1 < x0 or y1 < y0:
                continue
            yy, xx = np.mgrid[y0:y1 + 1, x0:x1 + 1]
            (ax, ay), (bx, by), (cx, cy) = uvs
            den = (by - cy) * (ax - cx) + (cx - bx) * (ay - cy)
            if abs(den) < 1e-9:
                continue
            l0 = ((by - cy) * (xx + 0.5 - cx) + (cx - bx) * (yy + 0.5 - cy)) / den
            l1 = ((cy - ay) * (xx + 0.5 - cx) + (ax - cx) * (yy + 0.5 - cy)) / den
            l2 = 1 - l0 - l1
            inside = (l0 >= -0.02) & (l1 >= -0.02) & (l2 >= -0.02)
            u = l0 * dl[0, 0] + l1 * dl[1, 0] + l2 * dl[2, 0]
            v = l0 * dl[0, 1] + l1 * dl[1, 1] + l2 * dl[2, 1]
            inside &= (u >= 0) & (u < 1) & (v >= 0) & (v < 1)
            if not inside.any():
                continue
            iu = np.clip((u * dw).astype(int), 0, dw - 1)
            iv = np.clip((v * dh).astype(int), 0, dh - 1)
            s = dec[iv, iu]
            a = s[..., 3] * op * inside
            px[y0:y1 + 1, x0:x1 + 1, :3] = px[y0:y1 + 1, x0:x1 + 1, :3] * (1 - a[..., None]) + s[..., :3] * a[..., None]
            painted += int(inside.sum())
    return painted


TANK = {"strap_in": 0.075, "strap_w": 0.014, "armhole": (0.062, 0.12), "front_drop": 0.07,
        "back_drop": 0.06, "neck_rise": 0.06, "top_only": 0.45}


def _tank_cover(rig, spec):
    """f(point in armature space) -> True where a strappy scoop-neck tank still
    covers. Sleeves, armholes, the neckline and the shoulder tops come off."""
    t = dict(TANK, **spec)
    up, fwd, left = _body_axes(rig)
    b = rig.data.bones
    mid = b["mixamorig:Spine2"].head_local
    sh = {sd: b["mixamorig:%sArm" % sd].head_local for sd in ("Left", "Right")}
    zs = (sh["Left"].dot(up) + sh["Right"].dot(up)) * 0.5
    half = abs((sh["Left"] - mid).dot(left))           # midline -> shoulder joint
    xs = half - t["strap_in"]                            # strap centre line
    rx, rz = t["armhole"]

    def covered(p):
        q = p - mid
        z = p.dot(up) - zs
        if z < -t["top_only"]:
            return True                                  # trousers / hem: untouched
        x = q.dot(left)
        ax = abs(x)
        xr = ax - half                                   # + = outward of the shoulder joint
        if xr > 0.0 and z > -0.32:
            return False                                 # sleeve
        if z > -rz and xr > -rx * min((z + rz) / (rz + t["neck_rise"]), 1.0):
            return False                                 # armhole: strap edge down to the armpit
        w = min(max(0.5 + q.dot(fwd) / 0.12, 0.0), 1.0)  # back -> front, blended round the sides
        drop = t["back_drop"] + (t["front_drop"] - t["back_drop"]) * w
        neck = -drop + (drop + t["neck_rise"]) * min(ax / xs, 1.0) ** 2
        if z < neck:
            return True                                  # body of the tank
        return abs(ax - xs) < t["strap_w"]               # above the neckline: only straps

    return covered


def trim_clothes(character, rig, look):
    """Cut garments per look.trim into a strappy tank top: split every edge where
    it crosses the shape's border (found by bisection), join the splits across
    each face, then delete the outside. Run before hide_covered so the skin under
    the cut-away parts stays."""
    import bmesh
    for obj in character:
        spec = next((v for k, v in look.get("trim", {}).items() if k in obj.name), None)
        if obj.type != "MESH" or spec is None:
            continue
        covered = _tank_cover(rig, spec)
        to_arm = rig.matrix_world.inverted() @ obj.matrix_world
        inside = lambda v: covered(to_arm @ v.co)
        bm = bmesh.new()
        bm.from_mesh(obj.data)
        # One subdivision near the border: a smoother cut line.
        border = [e for e in bm.edges if inside(e.verts[0]) != inside(e.verts[1])]
        near = {f for e in border for v in e.verts for f in v.link_faces}
        edges = {e for f in near for e in f.edges}
        bmesh.ops.subdivide_edges(bm, edges=list(edges), cuts=1, use_grid_fill=True)
        cuts = []
        for e in [e for e in bm.edges if inside(e.verts[0]) != inside(e.verts[1])]:
            a, b = e.verts
            ia = inside(a)
            lo, hi = 0.0, 1.0                   # fraction from a toward b
            for _ in range(12):
                mid = (lo + hi) * 0.5
                if covered(to_arm @ a.co.lerp(b.co, mid)) == ia:
                    lo = mid
                else:
                    hi = mid
            _, v = bmesh.utils.edge_split(e, a, (lo + hi) * 0.5)
            cuts.append(v)
        cutset = set(cuts)
        pairs = []
        for f in {f for v in cuts for f in v.link_faces}:
            vs = [v for v in f.verts if v in cutset]
            if len(vs) == 2:
                pairs.append(vs)
        for a, b in pairs:
            shared = set(a.link_faces) & set(b.link_faces)
            if shared and not any(e for e in a.link_edges if e.other_vert(a) is b):
                bmesh.ops.connect_verts(bm, verts=[a, b])
        touched = list({f for v in cuts for f in v.link_faces})
        bmesh.ops.triangulate(bm, faces=touched)        # faces the join missed: split them too
        out = {v for v in bm.verts if v not in cutset and not inside(v)}
        gone = [f for f in bm.faces if any(v in out for v in f.verts)]
        bmesh.ops.delete(bm, geom=gone, context="FACES")
        bm.normal_update()
        for v in bm.verts:                              # skin near the new edges isn't hidden:
            v.co += v.normal * spec.get("inflate", 0.004)   # lift the fabric off it
        bm.to_mesh(obj.data)
        bm.free()
        obj.data.update()
        tag = obj.name.split(".")[-1].lower()
        for other in character:
            for m in [m for m in other.modifiers if m.type == "MASK"]:
                if tag in (m.vertex_group or "").lower() or tag in m.name.lower():
                    other.modifiers.remove(m)   # its delete group hid the arms
        print("LOOK trim", obj.name, "cut edges", len(cuts), "faces", len(obj.data.polygons))


def _alpha_clip(obj):
    """Route each material's alpha through a Round node: glTF exports it as MASK."""
    for slot in obj.material_slots:
        mat = slot.material
        if not mat or not mat.use_nodes:
            continue
        nt = mat.node_tree
        for bsdf in [n for n in nt.nodes if n.type == "BSDF_PRINCIPLED"]:
            sock = bsdf.inputs["Alpha"]
            if not sock.links:
                continue
            src = sock.links[0].from_socket
            if src.node.type == "MATH" and src.node.operation == "ROUND":
                continue
            rnd = nt.nodes.new("ShaderNodeMath")
            rnd.operation = "ROUND"
            nt.links.new(src, rnd.inputs[0])
            nt.links.new(rnd.outputs[0], sock)
            bsdf.inputs["Roughness"].default_value = 1.0          # matte: no sheen on flipped halves
            if "Specular IOR Level" in bsdf.inputs:
                bsdf.inputs["Specular IOR Level"].default_value = 0.0
            if bsdf.inputs["Roughness"].links:
                nt.links.remove(bsdf.inputs["Roughness"].links[0])
            if bsdf.inputs["Normal"].links:                         # mirrored brow halves flip the
                nt.links.remove(bsdf.inputs["Normal"].links[0])     # normal map: one brow went grey


def _face_out(obj, rig):
    """Flip faces of a thin layer (brows, lashes) that point into the head, and give
    it head-outward shading normals (a stray normal made one brow catch a grey sheen)."""
    import bmesh
    head = rig.data.bones["mixamorig:Head"]
    centre = obj.matrix_world.inverted() @ rig.matrix_world @ ((head.head_local + head.tail_local) * 0.5)
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bad = [f for f in bm.faces if f.normal.dot(f.calc_center_median() - centre) < 0]
    bmesh.ops.reverse_faces(bm, faces=bad)
    bm.to_mesh(obj.data)
    bm.free()
    # Shade like the skin beneath: normals straight out from the head's centre.
    me = obj.data
    me.normals_split_custom_set_from_vertices([(v.co - centre).normalized() for v in me.vertices])
    me.update()
    return len(bad)


def apply_look(character, object_type, rig, look, base_dir):
    import numpy as np
    recolor = look.get("recolor", {})
    for obj in character:
        if obj.type != "MESH":
            continue
        kind = object_type(obj)
        if kind in look.get("alpha_clip", ()):
            _alpha_clip(obj)
            flipped = _face_out(obj, rig)
            print("LOOK alpha clip", obj.name, "flipped", flipped, "inward faces")
        key = next((k for k in recolor if k == kind or k in obj.name), None)
        if key:
            dark, light = (np.array(c, dtype=np.float32) for c in recolor[key])
            for mat, node in _diffuse_nodes(obj):
                px = _pixels(node.image)
                lum = px[..., 0] * 0.3 + px[..., 1] * 0.59 + px[..., 2] * 0.11
                lum = lum / max(float(lum.max()), 1e-4)
                new = dark + (light - dark) * lum[..., None]
                if key in look.get("recolor_saturated_only", ()):    # e.g. an iris, not the white
                    rgb = px[..., :3]
                    sat = (rgb.max(-1) - rgb.min(-1)) / np.maximum(rgb.max(-1), 1e-4)
                    m = np.clip((sat - 0.15) / 0.15, 0, 1)[..., None]
                    new = px[..., :3] * (1 - m) + new * m
                px[..., :3] = new
                if kind in look.get("alpha_clip", ()):          # clipping thins faint strands: fill them in
                    px[..., 3] = np.clip(px[..., 3] * look.get("alpha_boost", 1.0), 0, 1)
                _store(node, px, "%s_%s_look" % (obj.name, key))
            print("LOOK recolor", obj.name, key)
        skin_keys = ("skin_tint", "freckles", "decals")
        if kind in ("Basemesh", "Proxymeshes") and any(k in look for k in skin_keys):
            for mat, node in _diffuse_nodes(obj)[:1]:
                px = _pixels(node.image)
                if "skin_tint" in look:
                    px[..., :3] *= np.array(look["skin_tint"], dtype=np.float32)
                specs = look.get("freckles", [])
                for spec in specs if isinstance(specs, list) else [specs]:
                    n = _paint_freckles(px, obj, rig, spec)
                    print("LOOK freckles", obj.name, n, "on", px.shape[1], "x", px.shape[0])
                for spec in look.get("decals", ()):
                    n = _paint_decal(px, obj, rig, spec, base_dir)
                    print("LOOK decal", spec["image"], "texels", n)
                _store(node, np.clip(px, 0, 1), obj.name + "_skin_look")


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
    if anims:
        add_grip_bones(rig)
    if os.environ.get("GRIP_PROBE"):    # debug: a handle-sized rod in each grip
        add_grip_probes(rig)
    character = [rig] + [o for o in rig.children if o.type == "MESH"]
    look = json.load(open(preset)).get("look")
    if look and look.get("trim"):
        trim_clothes(character, rig, look)          # before hiding: skin under cut sleeves stays
    hide_covered(character[1:], OS.get_object_type)
    make_opaque(character, OS.get_object_type)
    if look:
        apply_look(character, OS.get_object_type, rig, look, os.path.dirname(os.path.abspath(preset)))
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
