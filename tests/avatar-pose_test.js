import { AnimationMixer, Euler, Object3D, Vector3 } from 'three';
import { createIdleClip, CursorPose } from '../avatar-desktop/engine/avatar-pose.js';

function check(ok, message) {
  if (!ok) throw new Error(message);
}

Deno.test('fallback idle lowers both normalized upper arms without optional bones', () => {
  const root = new Object3D();
  const left = new Object3D();
  const right = new Object3D();
  root.add(left, right);
  const bones = { leftUpperArm: left, rightUpperArm: right };
  const mixer = new AnimationMixer(root);
  mixer.clipAction(createIdleClip({ getNormalizedBoneNode: name => bones[name] })).play();
  for (let i = 0; i < 60; i++) {
    mixer.update(0.1);
    check(new Vector3(1, 0, 0).applyQuaternion(left.quaternion).y < -0.9, 'left arm stays lowered');
    check(new Vector3(-1, 0, 0).applyQuaternion(right.quaternion).y < -0.9, 'right arm stays lowered');
  }
});

Deno.test('cursor offset stays bounded and restores the underlying head and eyes', () => {
  const head = new Object3D();
  const eyes = { yaw: 5, pitch: -4 };
  const cursor = new CursorPose(head, eyes);
  head.quaternion.setFromEuler(new Euler(0.1, -0.2, 0.13));
  const baseline = head.quaternion.clone();
  for (let i = 0; i < 300; i++) {
    cursor.restore();
    cursor.apply(28, 18, 1, 0.28);
    check(head.quaternion.angleTo(baseline) < 0.18, 'head offset must not accumulate');
    check(eyes.yaw === 28 && eyes.pitch === 18, 'eyes reach the target');
  }
  cursor.restore();
  check(head.quaternion.angleTo(baseline) < 1e-6, 'head returns to the underlying pose');
  check(eyes.yaw === 5 && eyes.pitch === -4, 'eyes return to the underlying pose');
  const withoutEyes = new CursorPose(head);
  withoutEyes.apply(-28, 18, 0.5, 0.28);
  withoutEyes.restore();
  check(head.quaternion.angleTo(baseline) < 1e-6, 'lookAt is optional');
});
