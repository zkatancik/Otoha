# Infrared compatibility evidence

Otoha can control an older stereo directly through a learned infrared remote, or use infrared to wake a network receiver. The first path needs an original infrared handset with Volume Up, Volume Down and Mute, plus an eligible learner. It works independently of the stereo brand. Power On and Standby are optional, separately learned buttons. The second path uses the receiver’s network profile for ordinary controls. The HK 3700 and HK 3770 have a built-in discrete Power On signal. [Setup and customer instructions](infrared-wake.md) · [Receiver wake profiles](standby-wake.md)

## Evidence by blaster

| Blaster | Identification and supported behavior | Evidence |
| --- | --- | --- |
| BroadLink RM families | 53 local UDP product IDs map to the two supported packet formats. The MAC identity survives address changes. Supports capture, replay, standalone remotes and the HK preset. Turn off **Lock device** for local control. | [Product IDs and classes](https://github.com/mjg59/python-broadlink/blob/master/broadlink/__init__.py) · [Local RM capture and send implementation](https://github.com/mjg59/python-broadlink/blob/master/broadlink/remote.py) |
| IRKit | Requires firmware built with `useCloudControl=false` after the [service shutdown](https://maaash.jp/2022/04/deprecating-irkit/). Discovers the vendor’s Bonjour service. The local GET consumes the previously received signal. Learning discards the old sample before prompting the user. Replay preserves the raw timing units and carrier frequency. The hardware supports standalone remotes and both wake modes. | [Manufacturer’s device API and formats](https://getirkit.com/en/) · [Device firmware](https://github.com/irkit/device/blob/master/firmware/src/IRKit/IRKitHTTPHandler.cpp) |
| Nature Remo | The seven local-API candidates are listed below. Discovery uses the Remo Bonjour service. The API returns the newest signal, with pulses in microseconds. Otoha waits for a fresh capture or an intervening empty buffer. It can replay the saved signal and send the HK preset. | [Nature developer platform and exceptions](https://developer.nature.global/en/) · [Local API schema](https://local-swagger.nature.global/) · [Manufacturer’s model IDs](https://support.nature.global/hc/ja/articles/900003939086) |
| Global Caché iTach, Flex and Global Connect IR | The multicast build recognizes vendor beacons and uses the first connector on the infrared module. The local TCP learner returns a carrier and pulse pairs. Otoha supports learned receiver wake and the HK preset. A Global Connect module can advertise as **IR3** or **IR**. | [Unified TCP API, including get_IRL and sendir](https://www.globalcache.com/files/docs/api-gc-unifiedtcp.pdf) · [Global Connect beacon format](https://www.globalcache.com/files/01-2020/API-GC-TCP_1.0.pdf) · [First IR connector by model](https://globalcache.zendesk.com/hc/en-us/articles/360026670491) |
| Global Caché GC-100 | The multicast build supports the GC-100-06 on output 2:1 and GC-100-12/18/18R on 4:1. The 18-inch family can advertise as GC-100-12. Otoha sends the HK preset after checking the connector is configured for IR. The network GC-100 family uses a different beacon UUID format from iTach. | [GC-100 discovery](https://globalcache.zendesk.com/hc/en-us/articles/114094165192-Tech-Tip-GC-100-Discovery-Beacon) · [Global Caché output map](https://globalcache.zendesk.com/hc/en-us/articles/360026670491) |
| Tasmota local HTTP IR | Requires Tasmota’s Bonjour advertisement, an IRsend GPIO, the NEC command and accessible local HTTP. The firmware profile covers configurable emitters, including the Athom Tasmota IR & RF433 Smart Bridge when configured accordingly. Otoha sends the HK preset. | [Tasmota IR commands](https://tasmota.github.io/docs/IR-Remote/) · [Athom product](https://www.athom.tech/blank-1/tasmota-ir-controller) |
| ESPHome local HTTP IR | An explicitly configured node advertises the Otoha service and exposes an HK power button. Otoha checks the button identity with GET and presses it with POST. An ATOM Lite is a documented IR-transmitter board. The integration can also work with a configured ESP32 or ESP8266 and an IR transmitter. | [ESPHome REST API](https://esphome.io/web-api/) · [Additional mDNS services](https://esphome.io/components/mdns/) · [M5Stack ATOM Lite IR output](https://docs.m5stack.com/en/homeassistant/devices/atom_lite) |

The project has a physical test of an HK 3770 waking through a BroadLink RM4 mini. The automated tests exercise original and extended BroadLink framing, failed captures, HTTP timing units, stale captures, ESPHome entity negotiation, and Global Caché module addressing, learning and replay. They also check saved handset round trips and rejection of a mismatched blaster. These tests establish the command behavior against controlled fixtures. Individual model and firmware combinations can be reported separately when exercised on hardware. [Hardware observation](standby-wake.md#verifying-another-unit) · [Infrared fixture checks](../test/native/InfraredExpansionCheck.swift) · [BroadLink and pulse checks](../test/native/check.py)

### BroadLink identifiers

The discovery ID on a specific unit is more precise than the retail box name. The rows match the upstream local-protocol driver and Otoha's registry. **RM pro/pro+** is one ambiguous hardware identifier. Product IDs below are hexadecimal. [Upstream model registry](https://github.com/mjg59/python-broadlink/blob/master/broadlink/__init__.py) · [Otoha registry](../ios/Otoha/BroadLink.swift)

| Reported name | Product IDs |
| --- | --- |
| RM mini | 278F |
| RM mini 3 | 2737, 27B7, 27C2, 27C7, 27CC, 27CD, 27D0, 27D1, 27D3, 27DC, 27DE, 5F36, 6507, 6508 |
| RM pro/pro+ | 2712 |
| RM pro | 272A, 273D, 2787 |
| RM home | 277C, 2783 |
| RM plus | 278B, 27A1, 27A6 |
| RM pro+ | 2797, 279D, 27A9, 27C3 |
| RM4 mini | 51DA, 520C, 5216, 521C, 610E, 62BC, 648D, 653A |
| RM4C mini | 520D, 6070, 610F, 62BE, 6539 |
| RM4 TV mate | 5209, 5212 |
| RM4C mate | 5211 |
| RM4S | 6364 |
| RM4 pro | 520B, 5213, 6026, 61A2, 649B, 653C |
| RM4C pro | 5218, 6184 |

### Nature and Global Caché names

Nature’s model IDs are Remo 1 **Remo-01**, Remo 2 **Remo-1W2**, Remo 3 **Remo-1W3**, Remo mini **Remo-2W1**, Remo mini 2 **Remo-2W2**, mini 2 Premium Black **Remo-2B2**, and mini 2 Premium Nature Blue **Remo-2N2**. Support requires the local messages API. Nature excludes the nano from its local API and describes Lapis local support as future work. Otoha’s list also excludes the energy-management Remo E and E lite. [Nature model identification](https://support.nature.global/hc/ja/articles/900003939086) · [Local API availability](https://developer.nature.global/en/)

Global Caché’s supported receiver-wake emitters are **iTach IP2IR**, **iTach IP2IR-P (PoE)**, **iTach WF2IR**, **iTach Flex IP**, **Flex IP with PoE**, **Flex WiFi**, **Global Connect Infrared**, **GC-100-06**, **GC-100-12**, **GC-100-18** and **GC-100-18R**. Flex requires an IR accessory and correct port mode. The network learner is available on iTach, Flex and Global Connect IR. The GC-100 preset path selects its first physical IR port. These devices announce themselves periodically, so Otoha’s dedicated discovery can take about a minute. They are available for network-receiver wake in builds signed for multicast networking. [IP2IR and IP2IR-P](https://www.globalcache.com/products/itach/itach-ip/) · [Vendor discovery guide](https://www.globalcache.com/library/ihelp/) · [Flex setup](https://www.globalcache.com/wp-content/uploads/2025/04/ug_flex-flc.pdf) · [Unified API](https://www.globalcache.com/files/docs/api-gc-unifiedtcp.pdf)

## Configuring an ESPHome emitter

Add the following entries to an existing ESPHome node configuration, merging any existing web server, mDNS, transmitter or button sections. The example uses the ATOM Lite’s onboard infrared LED on GPIO12. Select the documented output pin and polarity for your hardware. The port in the service record must match the web server. Otoha uses an endpoint accessible on the home network without credentials. [ATOM Lite wiring](https://docs.m5stack.com/en/homeassistant/devices/atom_lite) · [ESPHome web server](https://esphome.io/components/web_server/) · [mDNS configuration](https://esphome.io/components/mdns/)

```yaml
web_server:
  port: 80

mdns:
  services:
    - service: _otoha-ir
      protocol: _tcp
      port: 80

remote_transmitter:
  pin: GPIO12
  carrier_duty_percent: 50%

button:
  - platform: template
    name: "Otoha HK Power On"
    on_press:
      - remote_transmitter.transmit_nec:
          address: 0x7080
          command: 0x3FC0
```

The example is specific to the HK 3700/3770 Power On code. ESPHome sends the 16-bit NEC address and command least-significant bit first. Reversing the two fields gives Otoha’s transmission-order frame `010E03FC`. Otoha recognizes the modern name-based button URL and the older object-ID URL. [NEC action and bit order](https://esphome.io/components/remote_transmitter/) · [ESPHome template buttons](https://esphome.io/components/button/template/) · [Validated HK preset](../scripts/ir_preset.py)

## Additional ecosystems evaluated

| Ecosystem | API route | What a future implementation entails |
| --- | --- | --- |
| SwitchBot Hub Mini / Hub 2 | SwitchBot documents an authenticated cloud API for infrared virtual remotes. | Account credentials, per-remote discovery, consent and usable audio commands. [SwitchBot API](https://github.com/OpenWonderLabs/SwitchBotAPI/blob/main/README.md) |
| Tuya Wi-Fi IR hubs | Tuya offers a cloud IR control and learning service. | Authorized project/account, linked devices and code-library or learned commands. [Tuya IR Control Hub API](https://developer.tuya.com/en/docs/cloud/ir-control-hub-open-service?id=Kb3oe2mk8ya72) |
| Tuya ZS06 over Zigbee | Zigbee2MQTT exposes learning, learned-code and send properties. | A paired Zigbee coordinator, MQTT broker, credentials and retained-state handling. [Zigbee2MQTT device implementation](https://www.zigbee2mqtt.io/devices/ZS06.html) |
| Logitech Harmony Hub | Hub-based Harmony products expose configured devices, activities and remote commands to local integrations. | Hub connection, target-device selection and command mapping. [Home Assistant’s Harmony integration](https://www.home-assistant.io/integrations/harmony/) |
| Bond Bridge | Bond’s local API provides token-authorized device actions and signal records. | Verify infrared capability on each bridge model, credential handling, and access to existing learned commands. [Bond Local API](https://docs-local.appbond.com/) |
| LIRC and Home Assistant | LIRC exposes configured remotes and named codes. Home Assistant's remote entities expose per-platform send/learn services. | Server authentication or local socket access, receiver selection and mapping of configured names to controls. [LIRC daemon](https://lirc.org/html/lircd.html) · [Home Assistant remote platform](https://www.home-assistant.io/integrations/remote) |
| ESPHome native IR proxy | ESPHome’s native API can expose its underlying receiver and transmitter as an IR proxy. | Native API negotiation, encrypted connections where configured and proxy entity selection. This is a separate integration from the supported web button above. [ESPHome IR/RF proxy](https://esphome.io/components/ir_rf_proxy/) |

Treat these rows as research leads. Before adding a product to the customer reference, record the exact hardware or firmware identity, discovery method, working command path, fixture or hardware evidence, and which controls were verified.
