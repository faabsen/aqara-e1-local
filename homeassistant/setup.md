# Home Assistant setup

1. **Mosquitto broker** (app/add-on `core_mosquitto`): add a dedicated login, e.g. `aqara-e1`.
   Put it in `camera/mqtt.conf` (see `camera/mqtt.conf.example`). The bridge uses MQTT discovery,
   so the device **"Aqara Camera E1"** appears automatically under the MQTT integration.
2. **Video (RTSP)**: add a *Generic Camera* with
   `rtsp://admin:123456@<CAMERA_IP>:8554/ch1`.
   These fixed credentials only exist while `persist.app.debug_log=true` (the modified rootfs sets it);
   in normal mode `rtsp -a` generates random credentials on every start.
3. **Person/motion sensor (optional)**: remove the camera from Apple Home, then pair it to HA with
   the *HomeKit Device* integration (setup code is on the camera label). Gives a local ~1 s motion sensor.
4. **Back into Apple Home with HKSV (optional)**: HomeKit Bridge in *accessory* mode for the RTSP
   camera: `video_codec: copy`, `support_audio: true`, `camera_mode: secure_video`,
   `linked_motion_sensor:` the mirror from `template_motion_mirror.md`.
   Pan/tilt arrow buttons and the privacy switch can be exposed through a normal HomeKit Bridge
   (they show up as separate switch tiles; Apple Home has no PTZ controls in the camera view).
5. **Automation**: `automation_status_led_follows_privacy.yaml`.
