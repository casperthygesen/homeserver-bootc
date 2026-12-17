// The laptop camera (Intel IPU6) only works through libcamera and PipeWire. Without this Zen reads /dev/video* and lists the raw ipu6 nodes,
// which fail with NotReadableError. A default: the user can still change it in about:config.
pref("media.webrtc.camera.allow-pipewire", true);
