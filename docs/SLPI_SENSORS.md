# SLPI Sensors & Auto-Rotation Reference (Xiaomi Pad 5 / `nabu`)

Reference notes collected from a rooted Xiaomi Pad 5 (`nabu`, `CP2A.260605.016`) to support bringing up `LSM6DSO` accelerometer / auto-rotation via SLPI on `googlebook-nabu`.

## 1. Current State on `googlebook-nabu`
- `remoteproc_slpi` is already enabled in `0042-nabu-dts-SLPI-DSP-sensori-abilitato.patch` (`qcom/sm8150/xiaomi/nabu/slpi.mbn`).
- `qcom_pd_mapper` SLPI domains are patched in `0030-nabu-pd_mapper-domini-ADSP-SLPI-per-sm8150-come-sm83.patch`.
- `qrtr` is already built in `scripts/wifi/build_qcom_userspace.sh`.
- `Rotation.java` in `apps/penstatus` already writes `Settings.System.USER_ROTATION` (`0`..`3`).

## 2. Missing Pieces for Auto-Rotation
1. **FastRPC kernel support (`CONFIG_QCOM_FASTRPC`):**
   - Required to expose `/dev/fastrpc-sdsp` (or `adsprpc` device node) so userspace can serve sensor configs and persist calibration to SLPI.
2. **Sensor Registry Daemon (`hexagonrpcd`):**
   - On stock/AOSP `nabu`, `sscrpcd sensorspd` serves `/vendor/etc/sensors/sns_reg_config`, `/vendor/etc/sensors/config/*.json`, and `/mnt/vendor/persist/sensors/registry/` to SLPI.
   - On mainline/GKI, `linux-msm/hexagonrpc` (`hexagonrpcd`) provides the open-source equivalent.
3. **SSC QMI Client -> `Rotation.java` / Sensor HAL:**
   - Once SLPI loads `lsm6dso_0` and `sns_device_orient`, a lightweight QRTR/QMI SSC client can read orientation/accel events and call `Rotation.set()` (or feed a minimal `android.hardware.sensors` HAL).

## 3. Verified `nabu` Sensor Registry & Hardware Config

### `/vendor/etc/sensors/sns_reg_config`
```ini
version=6
file=hw_platform=/sys/devices/soc0/hw_platform
file=platform_subtype=/sys/devices/soc0/platform_subtype
file=platform_subtype_id=/sys/devices/soc0/platform_subtype_id
file=platform_version=/sys/devices/soc0/platform_version
file=soc_id=/sys/devices/soc0/soc_id
file=revision=/sys/devices/soc0/revision
file=output=/mnt/vendor/persist/sensors/registry/registry
property=persist.vendor.sensors.enable.property=/mnt/vendor/persist/sensors/registry/file1
property=persist.vendor.sensors.enable.property1=/mnt/vendor/persist/sensors/registry/file2
```

### `sm8150_lsm6dso_0.json` Key Parameters
- `hw_platform`: `["MTP", "Dragon", "Surf", "HDK", "NABU"]`
- `soc_id`: `["321", "339", "356"]`
- `bus_type`: `1` (SPI)
- `bus_instance`: `2`
- `max_bus_speed_khz`: `9600`
- `dri_irq_num`: `132` (`irq_pull_type: 2`, `irq_is_chip_pin: 1`, `irq_trigger_type: 3`)

### Key `/vendor/etc/sensors/config/` Files
42 JSON files are used on `nabu`, including:
- `sm8150_lsm6dso_0.json`, `lsm6dso_0.json` (accel/gyro)
- `sns_device_orient.json` (device orientation)
- `sm8150_ak991x_0.json`, `ak991x_dri_0.json` (magnetometer)
- `sm8150_bu27030_0_back.json`, `sm8150_tcs3701.json` (ALS/proximity)
