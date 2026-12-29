"""Offline handshake with the bundled helper. No credentials or live socket."""
import json
import subprocess
import sys

with subprocess.Popen(["node", sys.argv[1], "--selftest"], text=True,
                      stdin=subprocess.PIPE, stdout=subprocess.PIPE) as helper:
    def send(command):
        print(json.dumps(command), file=helper.stdin, flush=True)

    def verify():
        delivered = []
        sent = False
        for line in helper.stdout:
            event = json.loads(line)
            if event["type"] == "ready":
                send({"cmd": "send", "id": "sample", "jid": "42@lid", "text": "test"})
            elif event["type"] == "authorize":
                approved = event.get("alt") == "42@lid" or event["jid"] == "123-456@g.us"
                send({"cmd": "authorize", "request": event["request"], "allow": approved})
            elif event["type"] == "sent":
                sent = event.get("ok") and event.get("messageID") == "test-sample"
            elif event["type"] == "message":
                delivered.append(event["id"])
            elif event["type"] == "closed":
                return (sent and sorted(delivered) == ["M1", "M2"]
                        and event["reason"] == "selftest done")
        return False

    try:
        if not verify() or helper.wait(timeout=5) != 0:
            sys.exit("WhatsApp helper did not confirm the expected test messages")
    finally:
        if helper.poll() is None:
            helper.terminate()
