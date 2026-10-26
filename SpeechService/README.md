# Speech Service

Simple local server that services requests for screen reader speech, which it processes using [prismatoid](https://pypi.org/project/prismatoid/).

This is meant to only be used as a bridge for outputting screen reader speech in platforms that do not support direct FFI, such as mods for the game "Don't Starve". Therefore for security it only listens for requests from localhost.

## Usage

```bash
python main.py [--port <port>]
```

## Parameters
- port (Optional): Port for the server to listen for connections. Defaults to 8080.

## Endpoints

### Speak
Takes text from request body and outputs it using prismatoid.

#### Request
- Path: /speak
- Method: POST
- Body: Plain text

#### Response
- 200: Ok

