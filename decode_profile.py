import base64
import zlib
import json
import sys

# Read the profile
with open(sys.argv[1], "rb") as f:
    data = f.read()

# Remove the 10-byte KLEI header
payload = data[10:]

# Remove the 25-character metadata prefix
compressed = base64.b64decode(payload[25:])

# Decompress using raw DEFLATE (-15)
decoded = zlib.decompress(compressed, -15)

# Parse JSON
profile = json.loads(decoded)

print(json.dumps(profile, indent=2))

# Inspect controls
controls = profile["controls"]
print("Number of control configurations:", len(controls))

# Decode the first control configuration
control_data = base64.b64decode(controls[0]["data"])
print("Control data size:", len(control_data))
