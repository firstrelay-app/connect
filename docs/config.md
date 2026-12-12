# Config formats

Generated from the TypeBox schemas FirstRelay checks every file against. A file with a field not listed here is refused.
The JSON Schema files are in `schema/`.

## Pager config

The box's pager, `/etc/firstrelay/pager.json`. JSON Schema: [schema/pager-config.json](schema/pager-config.json).

| Field | Type | Required |
| --- | --- | --- |
| `fr_mode` | `"dev"` or `"prod"` | yes |
| `files` | object | yes |
| `files.county` | string | yes |
| `files.state_dir` | string | yes |
| `files.snapshot` | string | yes |
| `files.keys` | string | yes |
| `files.box_key` | string | no |
| `snapshot_url` | string matching `^https?://` | no |
| `relays` | object | no |
| `relays.hub` | string matching `^https?://[^/]+/tone$` | yes |
| `relays.standby` | string matching `^https?://[^/]+/tone$` | no |
| `box` | string matching `^[a-z0-9-]{1,32}$` | yes |
| `listen` | object | yes |
| `listen.host` | string | yes |
| `listen.drill` | integer (≥ 0, ≤ 65535) | yes |
| `listen.journal` | integer (≥ 0, ≤ 65535) | yes |
| `status` | object | no |
| `status.pager` | string matching `^https?://` | yes |
| `status.hub_outside` | string matching `^https?://` | no |
| `status.hub_healthz` | string matching `^https?://` | no |
| `decoder` | object | no |
| `decoder.bin` | string | yes |
| `decoder.audio` | object | no |
| `decoder.audio.wav_file` | string | yes |
| `decoder.feeds` | array of object | no |
| `decoder.feeds[].feed` | string matching `^[a-z0-9-]{1,32}$` | yes |
| `decoder.feeds[].receiver` | object with one of `alsa`, `sdr`, `simplestream`, `rtp_opus` | yes |
| `decoder.feeds[].receiver.alsa` | object | yes |
| `decoder.feeds[].receiver.alsa.device` | string matching `^[A-Za-z0-9][A-Za-z0-9:=,_.-]{0,63}$` | yes |
| `decoder.feeds[].receiver.sdr` | object | yes |
| `decoder.feeds[].receiver.sdr.freq_hz` | integer (≥ 24000000, ≤ 1766000000) | yes |
| `decoder.feeds[].receiver.sdr.squelch` | integer (≥ 0, ≤ 1000) | yes |
| `decoder.feeds[].receiver.sdr.gain_db` | number (≥ 0, ≤ 50) | no |
| `decoder.feeds[].receiver.sdr.ppm` | integer (≥ -200, ≤ 200) | no |
| `decoder.feeds[].receiver.sdr.device` | integer (≥ 0, ≤ 15) | no |
| `decoder.feeds[].receiver.simplestream` | object | yes |
| `decoder.feeds[].receiver.simplestream.host` | string matching `^((25[0-5]\|2[0-4][0-9]\|1?[0-9]?[0-9])\.){3}(25[0-5]\|2[0-4][0-9]\|1?[0-9]?[0-9])$` | yes |
| `decoder.feeds[].receiver.simplestream.port` | integer (≥ 1024, ≤ 65535) | yes |
| `decoder.feeds[].receiver.simplestream.from` | string matching `^((25[0-5]\|2[0-4][0-9]\|1?[0-9]?[0-9])\.){3}(25[0-5]\|2[0-4][0-9]\|1?[0-9]?[0-9])$` | yes |
| `decoder.feeds[].receiver.simplestream.tg` | integer (≥ 1) | yes |
| `decoder.feeds[].receiver.simplestream.modulation` | `"fsk4"` or `"qpsk"` | no |
| `decoder.feeds[].receiver.simplestream.gain_db` | number (≥ 0, ≤ 50) | no |
| `decoder.feeds[].receiver.rtp_opus` | object | yes |
| `decoder.feeds[].receiver.rtp_opus.host` | string matching `^((25[0-5]\|2[0-4][0-9]\|1?[0-9]?[0-9])\.){3}(25[0-5]\|2[0-4][0-9]\|1?[0-9]?[0-9])$` | yes |
| `decoder.feeds[].receiver.rtp_opus.port` | integer (≥ 1024, ≤ 65535) | yes |
| `decoder.feeds[].receiver.rtp_opus.from` | string matching `^((25[0-5]\|2[0-4][0-9]\|1?[0-9]?[0-9])\.){3}(25[0-5]\|2[0-4][0-9]\|1?[0-9]?[0-9])$` | yes |

## Bridge config

The box's bridge, `/etc/firstrelay/bridge.json`, when the box serves call uploads. JSON Schema: [schema/bridge-config.json](schema/bridge-config.json).

| Field | Type | Required |
| --- | --- | --- |
| `fr_mode` | `"dev"` or `"prod"` | yes |
| `county_file` | string | yes |
| `sources` | array of object or object | yes |
| `sources[].id` | string matching `^[a-z0-9-]{1,40}$` | yes |
| `sources[].kind` | `"cc_jsonl"` or `"clip_drop"` or `"scripted_details"` or `"ttd_drop"` | yes |
| `sources[].dir` | string | yes |
| `sources[].captured_err_ms` | integer (≥ 0, ≤ 3600000) | yes |
| `sources[].map_file` | string | no |
| `sources[].id` | string matching `^[a-z0-9-]{1,40}$` | yes |
| `sources[].kind` | `"call_upload"` | yes |
| `sources[].feed` | string matching `^[a-z0-9-]{1,32}$` | yes |
| `sources[].key_file` | string | yes |
| `sources[].captured_err_ms` | integer (≥ 0, ≤ 3600000) | yes |
| `state_dir` | string | yes |
| `box` | string matching `^[a-z0-9-]{1,32}$` | yes |
| `keys_file` | string | yes |
| `device_key_file` | string | no |
| `listen` | object | no |
| `listen.host` | string | yes |
| `listen.port` | integer (≥ 0, ≤ 65535) | yes |
| `county_key_id` | string matching `^[a-z0-9-]{1,32}$` | no |
| `call_upload` | object | no |
| `call_upload.host` | string | yes |
| `call_upload.port` | integer (≥ 0, ≤ 65535) | yes |

## Join ask

What install.sh posts to the hub (`POST /join`): every field it sends about this machine. JSON Schema: [schema/join-ask.json](schema/join-ask.json).

| Field | Type | Required |
| --- | --- | --- |
| `v` | `2` | yes |
| `host` | string matching `^[a-z0-9-]{1,32}$` | yes |
| `role` | `"box"` or `"feeder"` | yes |
| `gear` | object | yes |
| `gear.arch` | `"amd64"` or `"arm64"` | yes |
| `gear.pi` | boolean | yes |
| `gear.lan` | string matching `^((25[0-5]\|2[0-4][0-9]\|1?[0-9]?[0-9])\.){3}(25[0-5]\|2[0-4][0-9]\|1?[0-9]?[0-9])$` | no |
| `gear.trunk_recorder` | boolean | yes |
| `gear.sdrtrunk` | boolean | yes |
| `gear.sound_cards` | integer (≥ 0, ≤ 99) | yes |
| `gear.sdr_dongles` | integer (≥ 0, ≤ 99) | yes |
| `wg_key` | string matching `^[A-Za-z0-9_-]{43}$` | yes |
| `seal_key` | string matching `^[A-Za-z0-9_-]{43}$` | no |
| `box_spki` | string matching `^MCowBQYDK2VwAyEA[A-Za-z0-9_-]{43}$` | no |
| `code` | string matching `^[A-Za-z0-9_-]{43}$` | no |
