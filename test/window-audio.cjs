const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
class AudioNode {
  constructor(context) { this.context = context; this.connections = []; }
  connect(destination, ...ports) { this.connections.push([destination, ...ports]); return destination; }
  disconnect(...args) { this.disconnected = args; }
}
class Context {
  constructor() { this.destination = new AudioNode(this); this.created = []; }
  createGain() { const node = new AudioNode(this); node.gain = {value: 1}; this.created.push(node); return node; }
  suspend() { throw Error('Mute must not suspend audio'); }
  resume() { return Promise.resolve('running'); }
}
class HTMLMediaElement {
  get muted() { return this.nativeMuted || false; }
  set muted(value) { this.nativeMuted = value; }
  play() { return this.playPromise ||= Promise.resolve('playing'); }
  pause() { throw Error('Mute must not pause playback'); }
}
class OfflineAudioContext extends Context {}
const elements = [];
const sandbox = {window: {}, AudioNode, HTMLMediaElement, OfflineAudioContext,
  document: {addEventListener() {}, querySelectorAll() { return elements; }}};
vm.runInNewContext(fs.readFileSync('macos/WindowAudio.js', 'utf8'), sandbox);
const mute = sandbox.window.__roVisualMute;
mute.setMuted(true);
const offline = new OfflineAudioContext();
new AudioNode(offline).connect(offline.destination);
assert.equal(offline.created.length, 0, "Do not silence offline-generated game assets");
const context = new Context(), source = new AudioNode(context);
assert.equal(source.connect(context.destination, 0, 0), context.destination);
const gate = context.created[0];
assert.equal(gate.gain.value, 0);
assert.equal(gate.connections[0][0], context.destination);
assert.equal(source.connections[0][0], gate);
source.disconnect(context.destination, 0, 0);
assert.deepEqual(source.disconnected, [gate, 0, 0]);
source.disconnect(0);
assert.deepEqual(source.disconnected, [0]);
source.disconnect();
assert.deepEqual(source.disconnected, []);
const internal = new AudioNode(context);
assert.equal(source.connect(internal), internal);
assert.equal(context.created.length, 1);
const detached = new HTMLMediaElement();
const promise = detached.play();
assert.equal(detached.nativeMuted, true);
assert.equal(detached.play(), promise);
detached.muted = false; // A page preference must not defeat window mute.
assert.equal(detached.nativeMuted, true);
const pageMuted = new HTMLMediaElement();
pageMuted.muted = true;
elements.push(pageMuted);
mute.setMuted(false);
assert.equal(gate.gain.value, 1);
assert.equal(detached.nativeMuted, false); // Also restore non-DOM new Audio().
assert.equal(pageMuted.nativeMuted, true); // Preserve page-owned preference.
mute.setMuted(true);
const secondContext = new Context();
new AudioNode(secondContext).connect(secondContext.destination);
assert.equal(secondContext.created[0].gain.value, 0);
Promise.all([promise, context.resume()]).then(values => {
  assert.deepEqual(values, ['playing', 'running']);
  console.log('Window audio routing, restore, disconnect and playback-promise checks passed');
});
