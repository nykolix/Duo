import asyncio
import base64
import json
import os

import websockets


def decode_super(value):
    if not value:
        return {}
    try:
        padded = value + "=" * (-len(value) % 4)
        data = json.loads(base64.urlsafe_b64decode(padded.encode()).decode())
        return data if isinstance(data, dict) else {}
    except Exception:
        return {}


async def main():
    token = (os.environ.get("TOKEN") or "").strip()
    if not token:
        raise SystemExit("No Discord token in dispatch payload")

    try:
        minutes = float(os.environ.get("MINUTES") or "5")
    except ValueError:
        minutes = 5
    minutes = max(1, min(minutes, 360))

    super_value = (os.environ.get("SUPER_PROPS") or "").strip()
    user_agent = (os.environ.get("USER_AGENT") or "").strip()
    properties = decode_super(super_value)
    if not properties:
        properties = {
            "os": "iOS",
            "browser": "Discord iOS",
            "device": "iPhone14,5",
            "system_locale": "en-US",
            "has_client_mods": False,
            "client_version": "227.0",
            "release_channel": "stable",
            "client_build_number": 58755,
            "browser_user_agent": user_agent or "Discord/58755 CFNetwork/1494.0.7 Darwin/23.4.0",
            "browser_version": "",
            "os_version": "17.4.1",
            "device_vendor_id": "",
            "design_id": 2,
        }

    headers = {
        "User-Agent": user_agent or properties.get("browser_user_agent", ""),
        "X-Super-Properties": super_value,
        "X-Discord-Locale": "en-US",
        "Accept-Language": "en-US,en;q=0.9",
        "Origin": "https://discord.com",
    }
    headers = {key: value for key, value in headers.items() if value}

    url = "wss://gateway.discord.gg/?encoding=json&v=9"
    try:
        ws = await websockets.connect(url, additional_headers=headers, max_size=None)
    except TypeError:
        ws = await websockets.connect(url, extra_headers=headers, max_size=None)

    async with ws:
        hello = json.loads(await ws.recv())
        interval = float(hello.get("d", {}).get("heartbeat_interval", 41250)) / 1000.0
        interval = max(interval, 1.0)
        sequence = None
        stopped = asyncio.Event()

        async def heartbeat():
            while not stopped.is_set():
                await asyncio.sleep(interval)
                if stopped.is_set():
                    return
                try:
                    await ws.send(json.dumps({"op": 1, "d": sequence}))
                except Exception:
                    return

        await ws.send(json.dumps({"op": 1, "d": None}))

        identify = {
            "op": 2,
            "d": {
                "token": token,
                "capabilities": 1734653,
                "properties": properties,
                "compress": False,
                "client_state": {
                    "guild_versions": {},
                    "highest_last_message_id": "0",
                    "read_state_version": 0,
                    "user_guild_settings_version": -1,
                    "user_settings_version": -1,
                    "private_channels_version": "0",
                    "api_code_version": 0,
                },
                "presence": {
                    "status": "online",
                    "since": 0,
                    "activities": [],
                    "afk": False,
                },
                "qos_token": "CgIIAQ==",
            },
        }
        await ws.send(json.dumps(identify))

        heartbeat_task = asyncio.create_task(heartbeat())
        loop = asyncio.get_running_loop()
        end = loop.time() + minutes * 60.0

        try:
            while True:
                remaining = end - loop.time()
                if remaining <= 0:
                    break
                try:
                    raw = await asyncio.wait_for(ws.recv(), timeout=remaining)
                except asyncio.TimeoutError:
                    break
                except Exception:
                    break

                try:
                    message = json.loads(raw)
                except Exception:
                    continue

                if isinstance(message.get("s"), int):
                    sequence = message["s"]

                opcode = message.get("op")
                if opcode == 1:
                    try:
                        await ws.send(json.dumps({"op": 1, "d": sequence}))
                    except Exception:
                        break
                elif opcode == 7:
                    # Discord asked us to reconnect; the relay ends
                    # cleanly and Uno reconnects when opened.
                    break
                elif opcode == 9:
                    break
        finally:
            stopped.set()
            heartbeat_task.cancel()
            try:
                await ws.close()
            except Exception:
                pass


asyncio.run(main())
