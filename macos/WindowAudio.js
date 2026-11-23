// Window-local output muting. Never suspend an AudioContext or media playback:
// games may await audio promises before completing a frame or loading a scene.
(() => {
  if (window.__roVisualMute) return;
  let muted = false;
  const gates = new WeakMap();
  const outputs = new Set();
  const mediaStates = new WeakMap();
  const mediaElements = new Set();
  const media = HTMLMediaElement.prototype;
  const mutedProperty = Object.getOwnPropertyDescriptor(media, 'muted');
  const nativePlay = media.play;
  const applyMedia = element => {
    mediaElements.add(element);
    if (!mediaStates.has(element)) mediaStates.set(element, mutedProperty.get.call(element));
    mutedProperty.set.call(element, muted || mediaStates.get(element));
  };
  Object.defineProperty(media, 'muted', {
    ...mutedProperty,
    set(value) {
      mediaElements.add(this);
      mediaStates.set(this, Boolean(value));
      mutedProperty.set.call(this, muted || Boolean(value));
    }
  });
  media.play = function (...args) {
    applyMedia(this);
    return nativePlay.apply(this, args);
  };
  document.addEventListener('play', event => {
    if (event.target instanceof HTMLMediaElement) applyMedia(event.target);
  }, true);
  const nativeConnect = AudioNode.prototype.connect;
  const nativeDisconnect = AudioNode.prototype.disconnect;
  AudioNode.prototype.connect = function (destination, ...ports) {
    if (destination === this.context.destination &&
        !(typeof OfflineAudioContext !== "undefined" && this.context instanceof OfflineAudioContext)) {
      let gate = gates.get(this.context);
      if (!gate) {
        gate = this.context.createGain();
        gate.gain.value = muted ? 0 : 1;
        nativeConnect.call(gate, destination);
        gates.set(this.context, gate);
        outputs.add(gate);
      }
      nativeConnect.call(this, gate, ...ports);
      return destination;
    }
    return nativeConnect.call(this, destination, ...ports);
  };
  AudioNode.prototype.disconnect = function (...args) {
    if (args[0] === this.context.destination && gates.has(this.context)) {
      args[0] = gates.get(this.context);
    }
    return nativeDisconnect.apply(this, args);
  };
  window.__roVisualMute = {
    setMuted(value) {
      muted = Boolean(value);
      for (const gate of outputs) gate.gain.value = muted ? 0 : 1;
      for (const element of document.querySelectorAll('audio,video')) mediaElements.add(element);
      for (const element of mediaElements) applyMedia(element);
    }
  };
})();
