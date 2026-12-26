"""Connect to several WeDo 2.0 hubs at once, colour their lights and run the motor on port A.

Usage: wedo-hub-test [ADDRESS ...]   (without addresses: the hubs in HUBS)
       wedo-hub-test --list          (the hubs in reach)
"""
import asyncio
import sys

from bleak import BleakClient, BleakScanner

HUB_SERVICE = "00001523-1212-efde-1523-785feabcd123"
OUTPUT_CHAR = "00001565-1212-efde-1523-785feabcd123"
INPUT_CMD_CHAR = "00001563-1212-efde-1523-785feabcd123"
COLORS = [3, 6, 9]  # blue, green, red
# The hubs at home
HUBS = [
    "24:71:89:17:05:65",  # 1.0.11
    "68:C9:0B:0F:48:07",  # hubhub567
    "A0:E6:F8:1E:54:FA",  # LPF2 Smart Hub 2 I/O
]


async def set_led(client, color_id):
    # RGB mode on port 6 (the light), then the colour
    await client.write_gatt_char(INPUT_CMD_CHAR, bytearray([1, 2, 6, 0x17, 1, 1, 0, 0, 0, 2, 1]))
    await client.write_gatt_char(OUTPUT_CHAR, bytearray([6, 4, 1, color_id]))


async def set_motor(client, port, speed):
    # port: 1 = A, 2 = B; speed: -100 to 100
    await client.write_gatt_char(OUTPUT_CHAR, bytearray([port, 1, 1, speed & 0xFF]))


async def list_hubs():
    print("Press the green button on the hubs...")
    for device in await BleakScanner.discover(timeout=10, service_uuids=[HUB_SERVICE]):
        print(device.address, device.name)


async def test(addresses):
    print("Press the green button on the hubs...")
    clients = [BleakClient(address) for address in addresses]
    try:
        for client in clients:
            await client.connect()
        await asyncio.gather(*(set_led(c, COLORS[i % len(COLORS)]) for i, c in enumerate(clients)))
        await asyncio.gather(*(set_motor(c, 1, 70) for c in clients))
        await asyncio.sleep(1.5)
        await asyncio.gather(*(set_motor(c, 1, 0) for c in clients))
        print("Done!")
    finally:
        for client in clients:
            await client.disconnect()


asyncio.run(list_hubs() if sys.argv[1:] == ["--list"] else test(sys.argv[1:] or HUBS))
