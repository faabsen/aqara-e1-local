# Motion mirror for HomeKit Secure Video

HKSV records when the linked motion sensor fires. The camera's own HomeKit motion sensor
(paired to HA via *HomeKit Device*) also fires when the camera pans/tilts itself, so a
template binary sensor filters out self-movement using the bridge's diagnostic `Moving` sensor.

Create via **Settings → Devices & services → Helpers → Template → Binary sensor**:

| Field | Value |
|---|---|
| Name | Aqara E1 Motion |
| Device class | Motion |
| Device | the RTSP stream camera's device (so HomeKit Bridge auto-links it) |
| State | `{{ is_state('binary_sensor.camera_e1_XXXX_motion_sensor', 'on') and not is_state('binary_sensor.aqara_camera_e1_moving', 'on') }}` |
| Availability | `{{ has_value('binary_sensor.camera_e1_XXXX_motion_sensor') }}` |

Replace `XXXX` with your camera's suffix (last 4 hex digits of its MAC).
