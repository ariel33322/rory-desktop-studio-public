import { AnimationClip, Euler, MathUtils, Quaternion, QuaternionKeyframeTrack } from 'three';

// Normalized VRM 1.0 humanoid axes make this independent of each rig's raw bone axes.
export function createIdleClip(humanoid) {
  const tracks = [];
  function rotation(bone, angles) {
    const node = humanoid.getNormalizedBoneNode(bone);
    if (!node) return;
    const values = angles.flatMap(([x, y, z]) =>
      new Quaternion().setFromEuler(new Euler(x, y, z)).toArray());
    tracks.push(new QuaternionKeyframeTrack(node.uuid + '.quaternion', [0, 2, 4], values));
  }
  for (const [side, sign] of [['left', -1], ['right', 1]]) {
    const arms = [[0, 0, sign * 1.19], [0, 0, sign * 1.17], [0, 0, sign * 1.19]];
    rotation(side + 'UpperArm', arms);
  }
  rotation('chest', [[0, 0, 0], [0.012, 0, 0], [0, 0, 0]]);
  return new AnimationClip('rory-import-idle', 4, tracks);
}

export class CursorPose {
  constructor(head, eyes) {
    this.head = head;
    this.eyes = eyes;
    this.baseRotation = new Quaternion();
    this.offset = new Quaternion();
    this.euler = new Euler(0, 0, 0, 'YXZ');
    this.active = false;
  }

  // Restore before the mixer even when the current clip has no head/eye tracks.
  restore() {
    if (!this.active) return;
    this.head.quaternion.copy(this.baseRotation);
    if (this.eyes) {
      this.eyes.yaw = this.baseYaw;
      this.eyes.pitch = this.basePitch;
    }
    this.active = false;
  }

  apply(yaw, pitch, attention, headShare) {
    this.active = true;
    this.baseRotation.copy(this.head.quaternion);
    if (this.eyes) {
      this.baseYaw = this.eyes.yaw;
      this.basePitch = this.eyes.pitch;
      this.eyes.yaw = MathUtils.lerp(this.baseYaw, yaw, attention);
      this.eyes.pitch = MathUtils.lerp(this.basePitch, pitch, attention);
    }
    const share = headShare * attention;
    this.euler.set(MathUtils.degToRad(pitch * share * 0.6), MathUtils.degToRad(yaw * share), 0);
    this.head.quaternion.multiply(this.offset.setFromEuler(this.euler));
  }
}
