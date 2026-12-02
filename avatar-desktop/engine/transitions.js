export class PoseTransition {
  constructor(seconds = .61) {
    this.seconds = seconds;
    this.weights = new Map();
    this.elapsed = 0;
  }
  start(next) {
    this.startWeights = new Map(this.weights);
    this.weights.set(next, this.weights.get(next) ?? 0);
    this.target = next;
    this.elapsed = 0;
    this.update(0);
  }
  update(delta) {
    if (!this.target) return;
    this.elapsed = Math.min(this.seconds, this.elapsed + delta);
    const t = this.elapsed / this.seconds;
    const eased = t*t*(3-2*t);
    for (const [action] of this.weights) {
      const from = this.startWeights.get(action) ?? 0;
      const weight = from + ((action === this.target ? 1 : 0) - from) * eased;
      action.setEffectiveWeight(weight);
      this.weights.set(action, weight);
    }
    if (t === 1) this.jump(this.target);
  }
  jump(next) {
    for (const action of this.weights.keys()) if (action !== next) action.stop();
    this.weights.clear();
    this.target = undefined;
    if (next) {
      next.setEffectiveWeight(1);
      this.weights.set(next, 1);
    }
  }
}
