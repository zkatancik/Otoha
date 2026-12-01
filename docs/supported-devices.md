# Supported stereos, music players and infrared blasters

Find **Supported devices** on Otoha’s setup screen or in the device search screen. Search by brand, model number or protocol, then open the entry for its controls and setup requirements. Choose **View in 3D** to rotate its enclosure illustration. This reference describes the accompanying source build. The [model index](../design/product-library.md) also links to the individual files.

For a network stereo, turn it on, join the same home network and choose **Find my stereo**. Otoha checks the controls the device offers. Unlisted models can qualify if they answer one of the supported protocols. For a stereo with an original infrared handset, choose **Teach an infrared remote** and use a compatible learning blaster.

**How to read the evidence.** A physical observation records what someone observed using Otoha on that hardware. A replay exercises Otoha against a saved device response. A published descriptor, owner report or manufacturer listing identifies a candidate for the stated controls. Firmware, optional modules, selected output and network settings can affect the result. Some entries are regional names, package names or hardware configurations.

## Harman remote

Harman’s local network remote controls. Features and optional infrared wake depend on the receiver profile. Paired, regional, and home-theater package names below may refer to the same receiver.

**Harman Kardon** · Otoha physical observations

HK 3770

The project observed local control traffic and tested infrared wake with a BroadLink RM4 mini. [Evidence](receiver.md)

**Harman Kardon** · Vendor documentation and owner reports

HK 3700

Uses the built-in HK 37xx infrared On signal with a compatible emitter. [Evidence](https://github.com/KarimGeiger/HKAPI)

**Harman Kardon** · Implemented model profile

- AVR 151, AVR 1510, AVR 161, AVR 1610, AVR 171, AVR 1710, AVR 151S, AVR 1510S, AVR 161S, AVR 1610S
- AVR 171S, AVR 1710S, AVR 170, AVR 1700, AVR 270, AVR 2700, AVR 370, AVR 3700, AVR 151/1510, AVR 151S/1510S
- AVR 161/1610, AVR 161S/1610S, AVR 171/1710, AVR 171S/1710S, AVR 170/1700, AVR 270/2700, AVR 370/3700, AVR 151/230, AVR 161/230, AVR 171/230
- AVR 151/230C, AVR 161/230C, AVR 171/230C, AVR 170/230C, AVR 151S/230C, AVR 161S/230C, AVR 171S/230C

Includes firmware-reported paired names and regional designations. [Evidence](device-compatibility.md)

**Harman Kardon** · Implemented model or package profile

- BDS G3, BDS 275, BDS 277, BDS 575, BDS 577, BDS 375, BDS 477, BDS 775, BDS 877, BDS 7773W
- BDS 235, BDS 535, BDS 280, BDS 580, BDS 280S, BDS 580S, BDS 335, BDS 635, BDS 380, BDS 480
- BDS 480W, BDS 680, BDS 780, BDS 780W, BDS 880, BDS 385S, BDS 485S, BDS 685S, BDS 785S, BDS 885S

Package numbers identify the receiver inside. BDS G3 is a discovery label shared by several models. [Evidence](device-compatibility.md)

**Harman Kardon** · Implemented Wi-Fi speaker profile

Aura, Aura Plus, Onyx

Original Wi-Fi versions; check the label carefully for similarly named Bluetooth-only Studio products. [Evidence](device-compatibility.md)

## MusicCast

Yamaha Extended Control v1. Otoha reads the main zone’s volume, mute, power and input capabilities.

**Yamaha** · Manufacturer-listed family member

- RX-A2A, RX-V6A, TSR-700, RX-V4A, TSR-400, CX-A5200, RX-A3080, RX-A2080, RX-A1080, RX-A880
- RX-A780, RX-A680, RX-V3085, RX-V2085, RX-V1085, RX-V685, RX-V585, RX-V485, RX-D485, RX-S602
- TSR-7850, HTR-5072, HTR-4072, MusicCast BAR 400 (YAS-408), MusicCast BAR 40 (YMS-4080), ATS-4080, MusicCast VINYL 500 (TT-N503), XDA-QS5400RK, RX-A3070, RX-A2070
- RX-A1070, RX-A870, RX-A770, RX-A670, RX-V683, RX-V583, RX-V483, HTR-5071, HTR-4071, R-N803/D
- R-N303/D, NP-S303, RX-A3060, RX-A2060, RX-A1060, RX-A860, RX-A760, RX-A660, RX-V781, RX-V681
- RX-V581, RX-V481, RX-V481D, TSR-7810, TSR-5810, HTR-6069, HTR-5069, HTR-4069, WXA-50, WXC-50
- YSP-2700, YAS-706, YAS-306, ISX-18/D, WX-010, R-N402/D, MCR-N570/D, MCR-N470/D, CRX-N470/D, CX-A5100
- RX-A3050, RX-A2050, RX-A1050, RX-A850, RX-A750, RX-A550, RX-AS710/D, RX-V3079, RX-V2079, RX-V1079
- RX-V779, RX-V679, RX-V579, RX-V479, RX-S601/D, TSR-7790, TSR-5790, HTR-6068, HTR-4068, YSP-5600
- YSP-1600, SRT-1500, ISX-80, WX-030, R-N602, NX-N500, MCR-N870/D, MCR-N670/D, CD-NT670/D

Match Extended Control capabilities at connection time. Slash-D regional pairs follow the manufacturer’s groupings. A MusicCast subwoofer by itself is not a full-range player. [Evidence](https://my.yamaha.com/en/audio/home-audio/explore/musiccast/compatibility.html)

**Yamaha** · Manufacturer-listed family member

MusicCast 20, MusicCast 50, RX-A8A, RX-A6A, RX-A4A

[Evidence](https://usa.yamaha.com/audio/home-audio/products/musiccast/)

**Yamaha** · Manufacturer-listed family member

R-N1000A, R-N800A, R-N600A

[Evidence](https://usa.yamaha.com/audio/home-audio/news/2023/yamaha-introduces-six-new-hi-fi-products.html)

**Yamaha** · Manufacturer-listed family member

R-N2000A

[Evidence](https://usa.yamaha.com/products/audio_visual/hifi_components/r-n2000a/)

## Denon/Marantz AVR

Receivers with a main-zone Deviceinfo.xml interface. Volume, mute, power and input selection depend on the device response.

**Denon** · Otoha replayed device information

AVC-X8500H, AVC-A10H, AVC-X3700H, AVR-1713, AVR-3313, AVR-X1100W, AVR-X2000, AVR-X2100W, AVR-X4000, AVR-X4100W, AVR-X4500H, DRA-N4

Model names come from the device responses. Some file names use a different retail designation. [Evidence](https://github.com/ol-iver/denonavr/tree/a8209c44f036661b2ec3e908510464f7904263a2/tests/xml)

**Marantz** · Otoha replayed device information

AV7703, M-CR510, M-CR610, NR1604, NR1609, SR5008, SR6011, SR6012

Model names come from the device responses. Some file names use a different retail designation. [Evidence](https://github.com/ol-iver/denonavr/tree/a8209c44f036661b2ec3e908510464f7904263a2/tests/xml)

## eISCP

Network receivers and players that answer eISCP and identify their main zone. Otoha checks the supported controls and enabled input selectors.

**Integra** · Otoha replayed device information

DRX-3.1, DRX-3.2, DRX-3.3, DRX-5.2, DSX-3, DTM-6, DTR-40.5

[Evidence](https://github.com/mkulesh/onpc/tree/81b55c2dd24b6f288ceb61a9777796e8a233cf7e/doc/ISCP/ReceiverInformation)

**Onkyo** · Otoha replayed device information

- CR-N575D, CR-N765, CR-N775, CR-N775D, HT-R693, HT-R695, NCP-302, NS-6130, NS-6170, R-N855
- TX-8130, TX-8150, TX-8250, TX-8270, TX-8390, TX-L20D, TX-L50, TX-NR474, TX-NR555, TX-NR575E
- TX-NR585, TX-NR626, TX-NR636, TX-NR646, TX-NR656, TX-NR676, TX-NR676E, TX-NR686, TX-NR696, TX-NR797
- TX-RZ630, TX-RZ70, TX-RZ730, TX-RZ840, TX-RZ900

NS-6130 and NS-6170 captures report fixed volume. [Evidence](https://github.com/mkulesh/onpc/tree/81b55c2dd24b6f288ceb61a9777796e8a233cf7e/doc/ISCP/ReceiverInformation)

**Pioneer** · Otoha replayed device information

HM76, HM86, HM86D, SC-LX502, SX-N30AE, VSX-1131, VSX-831, VSX-832, VSX-933, VSX-LX101, VSX-LX103, VSX-LX104, VSX-LX302, VSX-LX303, VSX-S520D

[Evidence](https://github.com/mkulesh/onpc/tree/81b55c2dd24b6f288ceb61a9777796e8a233cf7e/doc/ISCP/ReceiverInformation)

**TEAC** · Otoha replayed device information

NT-503

The NT-503 capture reports fixed volume. [Evidence](https://github.com/mkulesh/onpc/tree/81b55c2dd24b6f288ceb61a9777796e8a233cf7e/doc/ISCP/ReceiverInformation)

## BluOS

Network players with BluOS. Play or pause the current source and skip within a play queue. Variable outputs also offer volume and mute. Select the correct room on multi-zone hardware.

**Bluesound** · Manufacturer-listed family member

- PULSE CINEMA (P530), PULSE CINEMA MINI (P431), POWERNODE (N331), PULSE FLEX (P130), POWERNODE EDGE (N230), NODE ICON (N530), NODE (N132), NODE NANO (N030), NODE X (N131), NODE (N130)
- NODE 2i (N125), NODE 2 (N110), POWERNODE (N330), POWERNODE 2i with HDMI (N225v2), POWERNODE 2i (N225), POWERNODE 2 (N180), PULSE FLEX 2i (P125), PULSE FLEX (P100), PULSE M (P230), PULSE MINI 2i (P225)
- PULSE MINI (P200), PULSE 2i (P325), PULSE 2 (P310), PULSE SOUNDBAR+ (P430), PULSE SOUNDBAR 2i (P425), VAULT 2i (V525), VAULT 2 (V510)

[Evidence](https://support1.bluesound.com/hc/en-us/articles/360056643913-How-to-pair-a-PULSE-SUB-with-a-Bluesound-player)

**Bluesound** · Manufacturer-listed family member

NODE (N100), POWERNODE (N150), VAULT

[Evidence](https://www.bluesound.com/collections/all-products)

**Bluesound** · Manufacturer-listed family member

PULSE SOUNDBAR (P400)

[Evidence](https://support.bluos.net/hc/en-us/articles/360043743094-What-players-are-compatible-with-Home-Theater-Grouping)

**Bluesound** · Manufacturer-listed family member

PULSE (P300)

[Evidence](https://nadelectronics.com/wp1.nadelectronics.com/wp-content/uploads/2025/06/BluOS-Custom-Integration-API_v1.7.pdf)

**Bluesound Professional** · Manufacturer-listed family member

B100S, B160S, B170S, B400S, BCS300, BSP125, BSP200, BSP500, BSP1000

Per-stream ports matter on multi-zone installations. [Evidence](https://support.bluos.net/hc/en-us/articles/9987422664471-BluOS-4-18-18-and-previous-software-versions)

**Cyrus** · Manufacturer-listed family member

40 ST

[Evidence](https://cyrusaudio.com/products/40-st/)

**Cyrus** · Manufacturer-listed family member

Classic STREAM

[Evidence](https://cyrusaudio.com/products/classic-stream/)

**Cyrus** · Manufacturer-listed family member

Stream-XR

[Evidence](https://cyrusaudio.com/products/stream-xr/)

**DALI** · Manufacturer-listed family member

SOUND HUB + NPM-2i

The NPM-2i module must be installed in the full-size SOUND HUB. [Evidence](https://www.dali-speakers.com/en/products/equi/bluos-npm-2i/)

**Monitor Audio** · Manufacturer-listed family member

IMS-4

Multi-zone player. [Evidence](https://support.bluos.net/hc/en-us/articles/9987422664471-BluOS-4-18-18-and-previous-software-versions)

**NAD** · Manufacturer-listed family member

- C 3030S, C 658, C 700, C 700 V2, M10, M10 V2, M33, M33 V2, M50, M50.2
- M66, CI 580, CI 580 V2, CI 720, CI 720 V2, CI-S2, CI-SA2-120

For multi-zone chassis, use each advertised player port. On digital transports, available volume and mute depend on the output mode. [Evidence](https://support.bluos.net/hc/en-us/articles/9987422664471-BluOS-4-18-18-and-previous-software-versions)

**NAD** · Manufacturer-listed family member

M10 V3

[Evidence](https://support.bluos.net/hc/en-us/articles/360043743094-What-players-are-compatible-with-Home-Theater-Grouping)

**NAD** · Manufacturer-listed family member

C 399 + MDC2 BluOS-D, C 389 + MDC2 BluOS-D, C 3050 + MDC2 BluOS-D

The optional streaming module must be installed. [Evidence](https://support.bluos.net/hc/en-us/articles/9987422664471-BluOS-4-18-18-and-previous-software-versions)

**PSB** · Manufacturer-listed family member

Alpha iQ, iQ1, iQ2

[Evidence](https://support.bluos.net/hc/en-us/articles/9987422664471-BluOS-4-18-18-and-previous-software-versions)

**Roksan** · Manufacturer-listed family member

Attessa Streaming Amplifier

[Evidence](https://www.roksan.com/en/us/product-ranges/attessa-series-1g/attessa-streaming-amplifier/)

**Roksan** · Manufacturer-listed family member

Caspian 4G Streaming Amplifier

[Evidence](https://www.roksan.com/en/us/product-ranges/caspian-series-4g/caspian-4g-streaming-amplifier/)

**Roksan** · Manufacturer-listed family member

Caspian 4G Streaming Pre-Amplifier

[Evidence](https://www.roksan.com/en/product-ranges/caspian-series-4g/caspian-4g-streaming-pre-amplifier/)

## SoundTouch

A configured Bose SoundTouch system on the same LAN. Otoha checks local power state, volume, mute and available local inputs. Streaming-service availability depends on the product and service.

**Bose** · Manufacturer-listed family member

- Lifestyle 550, Lifestyle 600, Lifestyle 650, Lifestyle SoundTouch 135, Lifestyle SoundTouch 235, Lifestyle SoundTouch 525, Lifestyle SoundTouch 535, SoundTouch 10, SoundTouch 20, SoundTouch 20 Series II
- SoundTouch 20 Series III, SoundTouch 30, SoundTouch 30 Series II, SoundTouch 30 Series III, SoundTouch 120, SoundTouch 130, SoundTouch 220, SoundTouch 300 Soundbar, SoundTouch 520, SoundTouch Acoustimass 3 II
- SoundTouch Portable, SoundTouch Portable Series II, SoundTouch SA-4, SoundTouch SA-5, SoundTouch Soundbar System, SoundTouch Stereo JC, SoundTouch Stereo JC II, SoundTouch Wireless Link Adapter, Wave SoundTouch Music System, Wave SoundTouch Music System IV

SoundTouch system already configured on the LAN. Volume, mute, power and local inputs depend on the endpoints reported by the system. [Evidence](https://support.bose.com/article/lsst135-soundbar-download-the-bose-soundtouch-app-for-compatible-products---ka08c000000hgwkaau?language=en_US)

**Bose** · Manufacturer-listed family member

CineMate 120, CineMate 130, CineMate 220, CineMate 520, Lifestyle 135 Series II, Lifestyle 135 Series III, Lifestyle 235 Series II, Lifestyle 235 Series III, Lifestyle 525 Series II, Lifestyle 525 Series III, Lifestyle 535 Series II, Lifestyle 535 Series III, VideoWave III 46, VideoWave III 55

Requires the accessory SoundTouch wireless adapter connected and configured on the LAN. [Evidence](https://support.bose.com/article/lsst135-soundbar-download-the-bose-soundtouch-app-for-compatible-products---ka08c000000hgwkaau?language=en_US)

## HEOS

Network players that expose the HEOS local control interface. Select the named room for volume and mute. Playback depends on the source and grouping.

**Denon** · Published player response

HEOS 5, HEOS Drive

Choose the room or output by name. Each output must identify itself on the local network. [Evidence](heos.md)

**Denon** · Manufacturer-listed family member

Denon Home 150, Denon Home 150 NV, Denon Home 200, Denon Home 250, Denon Home 350, Denon Home 400, Denon Home 600, Denon Home Amp, Denon Home Sound Bar 550, PMA-900HNE

Set up HEOS on the home network first. Otoha checks the player’s identity and available controls. [Evidence](heos.md)

**Denon** · Manufacturer-listed family member

HEOS 1, HEOS 3, HEOS 7, HEOS 5 HS2, HEOS 7 HS2, HEOS Amp, HEOS Amp HS2, HEOS Link, HEOS Link HS2, HEOS AVR, HEOS Bar, HEOS HomeCinema, HEOS HomeCinema HS2

Firmware must report a matching address or serial number. Some older HEOS Link firmware omits both. [Evidence](heos.md)

**Marantz** · Manufacturer-listed family member

MODEL M1, MODEL M4, MODEL 40n, MODEL 60n

Set up HEOS first. On a multi-zone amp, choose the named output you want to control. [Evidence](https://www.marantz.com/en/category/amplifiers/)

## UPnP AV

Media renderers that advertise usable RenderingControl or AVTransport services. Volume and mute apply to the renderer output. Playback controls act on its current media. Supported actions vary by source. Enable local UPnP where required.

**IKEA / Sonos** · Published service descriptor

SYMFONISK Bookshelf (S21), SYMFONISK Bookshelf (S33)

Sonos S2 software with local UPnP enabled. Require advertised rendering actions. [Evidence](https://sonos.svrooij.io/services/rendering-control)

**Sonos** · Published service descriptor

Play:1 (S1 hardware), One (S13), One (S18), Beam (S14), Amp (S16), Move (S17), Roam (S27), Play:3 (S3), Ray (S36), One SL (S38), Era 100 (S39), Play:5 (S6), Playbar (S9)

Devices running S2 software with local UPnP enabled, volume/mute for renderer only when the action is offered. Excludes bonded satellites as independent rooms. The S1 code in Play:1 is a hardware identifier. [Evidence](https://sonos.svrooij.io/services/rendering-control)

**Sony** · Owner-tested renderer in another client

STR-DN2010, SA-NS400, SA-NS410, SA-NS300, SA-NS310

Owner verified the devices in an independent DLNA control point. Renderer controls apply to the streaming endpoint; physical amplifier behavior varies. [Evidence](https://community.symcon.de/t/upnp-dlna-for-ips-basics-and-first-how-to/32033)

**WiiM** · Manufacturer-listed family member

Mini

WiiM identifies this model as a digital media renderer. Controls depend on the advertised services and the selected output mode. [Evidence](https://www.wiimhome.com/langPdf/en/WiiM%20Mini%20UM.pdf#page=34)

**WiiM** · Manufacturer-listed family member

Pro

WiiM identifies this model as a digital media renderer. Controls depend on the advertised services and the selected output mode. [Evidence](https://www.wiimhome.com/langPdf/en/WiiM%20Pro%20UM.pdf#page=39)

**WiiM** · Manufacturer-listed family member

Pro Plus

WiiM identifies this model as a digital media renderer. Controls depend on the advertised services and the selected output mode. [Evidence](https://www.wiimhome.com/langPdf/en/WiiM%20Pro%20Plus%20UM.pdf#page=62)

**WiiM** · Manufacturer-listed family member

Amp

WiiM identifies this model as a digital media renderer. Controls depend on the advertised services and the selected output mode. [Evidence](https://www.wiimhome.com/langPdf/en/WiiM%20Amp%20UM.pdf#page=60)

**WiiM** · Manufacturer-listed family member

Ultra

WiiM identifies this model as a digital media renderer. Controls depend on the advertised services and the selected output mode. [Evidence](https://www.wiimhome.com/pdf/WiiM%20Ultra%20User%20Manual.pdf#page=67)

**WiiM** · Manufacturer-listed family member

Sound

WiiM identifies this model as a digital media renderer. Controls depend on the advertised services and the selected output mode. [Evidence](https://www.wiimhome.com/langPdf/en/WiiM%20Sound%20UM.pdf#page=34)

## OpenHome

Players that advertise OpenHome Volume or Playlist. Volume and mute require a controllable output. Transport operates on the player’s playlist. Available commands depend on the services the player exposes.

**Linn** · Protocol specification example

Sneaky DS, Akurate DSM

These models appear as device examples in the OpenHome specification. The advertised services and configuration determine controls. [Evidence](https://wiki.openhome.org/wiki/Av:Developer:Eriskay:DeviceService)

**LUMIN** · Manufacturer-listed family member

D3, T3X, X2, U2 MINI, U2, U2X

LUMIN documents OpenHome streaming support. Complete initial setup in its app. Available volume controls depend on the output configuration. [Evidence](https://luminmusic.com/downloads/LUMIN-Family-Brochure-Nov-2025.pdf#page=2)

## Learned infrared

Choose Teach an infrared remote. Use a supported learning blaster and an original handset with separate Volume Up, Volume Down and Mute buttons. Power On and Standby are optional and each requires a dedicated button. The app can send those keys without a network connection to the stereo.

**Any brand** · Learns individual handset signals

Stereo, amplifier or receiver with a learnable infrared handset

Requires a BroadLink RM, IRKit, or local-API Nature Remo. Setup requires the original handset and a clear path between the emitter and the stereo. [Evidence](infrared-wake.md)

## IR blasters

Each blaster entry lists its available functions. Some can learn a standalone stereo remote, some can learn a network receiver’s Power On button, and some send the built-in HK 3700/3770 On signal.

**BroadLink** · 53 mapped product IDs. Original and extended local protocols passed fixture tests.

RM mini, RM mini 3, RM home, RM plus, RM pro, RM pro+, RM pro/pro+, RM4 mini, RM4C mini, RM4 TV mate, RM4C mate, RM4S, RM4 pro, RM4C pro

Standalone learned IR remote, learned network-receiver wake, or HK preset. Disable Lock device. RM pro/pro+ is the ambiguous 0x2712 identity. An HK 3770 and RM4 mini wake is physically recorded. [Evidence](https://github.com/mjg59/python-broadlink/blob/master/broadlink/__init__.py)

**ESPHome** · Vendor infrared hardware example; modern/legacy REST fixtures

Configured ESPHome IR transmitters, M5Stack ATOM Lite with Otoha IR configuration

HK 3700/3770 preset only. Requires the documented Otoha HK Power On button, local web server and _otoha-ir._tcp advertisement. Standard unopened devices need configuration. [Evidence](https://docs.m5stack.com/en/homeassistant/devices/atom_lite)

**Global Caché** · Vendor TCP/beacon formats; learner and sendir fixtures

iTach IP2IR, iTach IP2IR-P (PoE), iTach WF2IR, iTach Flex IP, iTach Flex IP with PoE, iTach Flex WiFi, Global Connect Infrared module (IR3 / IR)

Multicast build. First IR emitter connector; configure IR hardware/cable. HK preset or learned receiver wake. Separate GC IR modules each advertise themselves. [Evidence](infrared-compatibility-research.md)

**Global Caché** · Vendor GC-100 beacon and output map; modules 2 and 4 fixture-tested

GC-100-06, GC-100-12, GC-100-18, GC-100-18R

Multicast build, HK 3700/3770 preset only. First IR output is 2:1 on -06 or 4:1 on -12/-18/-18R. -18 series advertises as -12. [Evidence](https://globalcache.zendesk.com/hc/en-us/articles/114094165192-Tech-Tip-GC-100-Discovery-Beacon)

**IRKit** · Local API, capture and replay fixtures

IRKit

Standalone learned remote, learned wake, or HK preset. Device must already be on Wi-Fi. [Evidence](https://getirkit.com/en/)

**Nature** · Vendor model names and local API; capture and replay fixtures

Remo 1 (Remo-01), Remo 2 (Remo-1W2), Remo 3 (Remo-1W3), Remo mini (Remo-2W1), Remo mini 2 (Remo-2W2), Remo mini 2 Premium Black (Remo-2B2), Remo mini 2 Premium Nature Blue (Remo-2N2)

Standalone learned remote, learned wake, or HK preset when the unit offers the local API. Remo nano, Lapis, E and E lite are outside this list. [Evidence](https://developer.nature.global/en/)

**Tasmota** · Firmware protocol fixture; manufacturer example

Tasmota IRsend emitters, Athom Tasmota IR & RF433 Smart Bridge (IR only)

HK 3700/3770 preset only. Requires local HTTP without a password, Bonjour Tasmota advertisement and IRsend GPIO; product name alone cannot establish firmware settings. [Evidence](https://www.athom.tech/blank-1/tasmota-ir-controller)

## Keeping the list current

The app and this reference share the [device catalog](../ios/Otoha/supported-devices.json). When confirming a product, record the exact model, firmware, connection method, buttons tried and observed results. Add its evidence and setup notes to the catalog, then run `python3 scripts/device_directory.py` to refresh this page. The native checks flag an outdated reference.

For the underlying sources and test coverage, see the [network audio research](network-audio-research.md), [receiver profiles](device-compatibility.md), [eISCP captures](eiscp.md), [HEOS player notes](heos.md) and [infrared research](infrared-compatibility-research.md).
