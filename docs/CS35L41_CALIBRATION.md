# CS35L41 Quad-Speaker Calibration & Mixer Reference (Xiaomi Pad 5 / `nabu`)

Reference notes collected from a rooted Xiaomi Pad 5 (`nabu`) running stock/AOSP-based Android (`CP2A.260605.016`) to help bring up full speaker-protection DSP on `googlebook-nabu`.

## 1. Hardware & I2C Mapping

All four Cirrus Logic `CS35L41` amplifiers sit on `i2c7` (`2-0040`..`2-0043`) and receive `QUAT_TDM_RX_0` (`48 kHz`, `4 channels`, `S24_LE`):

| Position | Prefix | I2C Address | `Channel Swap` | `ASPTX1..4 Slot Position` |
|---|---|---|---|---|
| Bottom Right | `BR` | `0x40` | `On` | `0` |
| Top Right | `TR` | `0x41` | `On` | `4` |
| Bottom Left | `BL` | `0x42` | `Off` | `5` |
| Top Left | `TL` | `0x43` | `Off` | `0` |

## 2. Stock Firmware & Scenario Delta Files (`/vendor/firmware/`)

Each amplifier expects its own tuning binary and scenario delta file (not a single shared `BR` file):

- **DSP Firmware:**
  - `cs35l41-dsp1-spk-prot.wmfw` (34,236 B)
  - `cs35l41-dsp1-spk-cali.wmfw` (34,236 B)
- **Per-Speaker Tuning Binaries:**
  - `{BL,BR,TL,TR}-cs35l41-dsp1-spk-prot.bin` (5,340 B each)
  - `{BL,BR,TL,TR}-cs35l41-dsp1-spk-cali.bin` (1,436 B each)
- **Fast Use Case Delta Files:**
  - `{BL,BR,TL,TR}-music.txt` (178–223 B each)
  - `{BL,BR,TL,TR}-voice.txt` (192–236 B each)
  - `{BL,BR,TL,TR}-misc.txt` (193 B each)

## 3. Per-Unit Factory Calibration (`/mnt/vendor/persist/audio/`)

Each tablet stores per-unit speaker DC resistance (`cal_r`) and ambient temperature in `/mnt/vendor/persist/audio/`:

- `cs35l41_cal_{bl,br,tl,tr}.bin` (4 bytes each)
- `cs35l41_cal_{bl,br,tl,tr}.txt` (75 bytes each), e.g.:
  ```text
  status = 1, Impedance = 6.98, cal_r = 9768, ambient = 23, checksum = 9769
  ```

## 4. Required Mixer Controls (`mixer_paths.xml`)

In addition to `DSP1 Preload Switch` and `Digital PCM Volume` (`817` = 0 dB), the working `nabu` configuration sets:

- **TDM:** `QUAT_TDM_RX_0 SampleRate = KHZ_48`, `Channels = Four`, `Format = S24_LE`
- **DSP Routing:** `DSP RX1 Source = ASPRX1`, `DSP RX2 Source = ASPRX2`, `ASPRX1 Slot Position = 4`, `ASPRX2 Slot Position = 5`, `ASPTX Ref = Ref` (in `DSP` mode)
- **Protection / Boost:** `Boost Class-H Tracking Enable = 1`, `Boost Target Voltage = 0`, `DRE DRE Switch = 1`, `PCM Soft Ramp = 4ms`, `AMP PCM Gain = 18`, `VPBR Config = 33575688`, `Noise Gate Config = 16245`
- **Firmware / Delta:** `DSP1 Firmware = Protection`, `Fast Use Case Delta File`, `Fast Use Case Switch Enable = 1`

## 5. Status vs `v0.4.12` Release
Inspecting `vendor_b.img` from `googlebook-nabu-v0.4.12` (newer than `main`):
- **Already implemented in `v0.4.12`:** `{BL,BR,TL,TR}-cs35l41-dsp1-spk-prot.bin` in `/vendor/firmware/cirrus/`, reading `/mnt/vendor/persist/audio/cs35l41_cal_*.txt`, writing `CAL_R`/`CAL_AMBIENT`/`CAL_STATUS`/`CAL_CHECKSUM`, and switching `PCM Source = DSP`.
- **Still missing in `v0.4.12`:** `{BL,BR,TL,TR}-{music,voice,misc}.txt` delta files, `Channel Swap` (`TR/BR=On`, `TL/BL=Off`), `DSP RX1/RX2 Source`, `ASPRX1/2 Slot Position`, `ASPTX1..4 Slot Position`, `ASPTX Ref`, `Boost Class-H Tracking Enable`, `DRE DRE Switch`, `VPBR Config`, `Noise Gate Config`, `AMP PCM Gain`, and `QUAT_TDM_RX_0` `SampleRate`/`Channels`/`Format`.
