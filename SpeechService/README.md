# Speech Service

Simple local server that services requests for screen reader speech, which it processes using [prismatoid](https://pypi.org/project/prismatoid/) and outputs through NVDA.

This is meant to only be used as a bridge for outputting screen reader speech in platforms that do not support direct FFI, such as mods for the game "Don't Starve". For security it binds only to `127.0.0.1`, so it cannot receive connections from other machines.

## Usage

```bash
python main.py [--port <port>]
```

## Parameters
- port (Optional): Port for the server to listen for connections. Defaults to 8080.

The port must be between 1 and 65535.

## Endpoints

### Speak
Takes text from request body and outputs it using prismatoid.

#### Request
- Path: /speak
- Method: POST
- Body: Plain text
  - Text must be UTF-8 and non-empty.

#### Response
- 200: Ok
- 400: Missing or invalid `Content-Length`, incomplete body, invalid UTF-8, or an empty body.
- 404: Unknown path.
- 405: A method other than `POST` was sent to `/speak`.
- 500: Prism could not output the supplied text.

## Example

With the server running, send text with:

```powershell
curl.exe -X POST --data-binary "Hello from the speech service" http://127.0.0.1:8080/speak
```

