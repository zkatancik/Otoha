# Use an infrared blaster

## Control a stereo without Wi-Fi

A BroadLink RM, IRKit, or local-API Nature Remo can learn your stereo’s Volume Up, Volume Down and Mute buttons. This works with an amplifier, receiver, powered speaker or soundbar that accepts those infrared commands. The stereo can stay off your network. Your iPhone and blaster must share a home network.

IRKit requires offline-capable firmware built with `useCloudControl=false`. Factory firmware disables the LAN API when it cannot reach the retired IRKit service. [IRKit service notice](https://maaash.jp/2022/04/deprecating-irkit/) · [Firmware change](https://github.com/irkit/device/pull/6)

1. Set up the blaster on your home Wi-Fi and place its emitter within sight of the stereo. For BroadLink, turn off **Lock device** in its app.
2. Open the stereo search screen and choose **Teach an infrared remote**. Enter a name, tap **Find a blaster**, and select yours.
3. For each volume and mute button, tap **Learn**. When prompted, aim the original handset at the blaster and press the matching button once. You can relearn an individual button.
4. If the handset has separate Power On and Standby buttons, teach either or both. Leave these blank when the handset has a single power toggle.
5. Tap **Save infrared remote**. Otoha stores the learned signals on your iPhone and links that stereo. Setup captures the keys without transmitting them. Volume and mute are also available in Control Center.

The connection indicator shows whether Otoha can reach the blaster. Older infrared stereos generally send no response to the phone. If the signal is sent but the stereo stays unchanged, check line of sight, emission direction, and whether the original remote still operates it.

## Wake a linked network receiver

When an eligible receiver goes offline in standby, Otoha can send Power On through a compatible IR emitter. Ordinary controls continue over the receiver’s network connection.

1. Link the receiver while it is awake. Choose **Connect an IR blaster**, or open **Power → Infrared wake** later.
2. Set up the blaster on your home network. For a Global Caché unit, attach the emitter to the first infrared output and select IR mode where configurable.
3. Tap **Find a blaster**. On a multicast-enabled Otoha build, use the separate Global Caché search for iTach, Flex, Global Connect IR and GC-100. Discovery can take about a minute.
4. **HK 3700 and HK 3770** use the built-in discrete On signal. **Eligible learned-wake receivers**, including the AVR 170/1700, 370/3700 and 151S/1510S, need the original remote and a compatible learner. Select AVR mode on the original remote where applicable. Wait for the listening prompt and press its discrete On key once.
5. Tap **Power on** when you want to send the linked signal. The iPhone stores each blaster and learned signal with its receiver. [Wake behavior by model](standby-wake.md)

| Blaster | Standalone learned remote | Learned network-receiver wake | Built-in HK 3700/3770 wake |
| --- | --- | --- | --- |
| BroadLink RM infrared families | Yes | Yes | Yes |
| IRKit with offline-capable firmware | Yes | Yes | Yes |
| Nature Remo with the local messages API | Yes | Yes | Yes |
| Global Caché iTach IP2IR / WF2IR, Flex with IR, Global Connect IR | — | Yes, multicast build | Yes, multicast build |
| Global Caché GC-100-06 / 12 / 18 / 18R | — | — | Yes, multicast build |
| Tasmota with Bonjour, local HTTP and IRsend output | — | — | Yes |
| ESPHome with Otoha HK Power On configuration | — | — | Yes |

[Exact blaster models, programming instructions and evidence](infrared-compatibility-research.md)
