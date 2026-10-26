-- Speech Bridge POC for the original single-player Don't Starve.
-- Sends one HTTP POST when modmain.lua is loaded.
-- The local service should listen on 127.0.0.1:8080 and accept POST /speak
-- with the spoken text as the raw request body.

local SPEECH_URL = "http://127.0.0.1:8080/speak"
local MESSAGE = "Don't Starve speech bridge test. The accessibility mod has loaded."

print("[Speech Bridge POC] modmain.lua loaded; submitting test speech request.")

local function OnSpeechRequestComplete(response, is_successful, result_code)
    print("[Speech Bridge POC] HTTP request completed. success="
        .. tostring(is_successful)
        .. ", code=" .. tostring(result_code))

    if not is_successful then
        print("[Speech Bridge POC] Request failed. Is the local speech service running on 127.0.0.1:8080?")
    end
end

-- The original game's mod sandbox does not expose TheSim directly while
-- modmain.lua is loading. Its documented mod environment does expose the
-- actual game globals through GLOBAL, including the already-created TheSim.
GLOBAL.TheSim:QueryServer(
    SPEECH_URL,
    OnSpeechRequestComplete,
    "POST",
    MESSAGE
)

print("[Speech Bridge POC] QueryServer call submitted.")
