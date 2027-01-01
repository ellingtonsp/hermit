# Voice: phone-call design

This replaces the basic voice loop in `Hermit/Core/VoiceSession.swift`. You talk to a live voice agent as
in a phone call, it hands jobs to the real bot, and it speaks back a short summary. While the bot works,
it tells you it's still going, and you hear quiet typing in the background.

**Status:** built in `Hermit/Core/CallSession.swift`, `LiveVoice.swift`, `VoiceLink.swift` and
`TypingSound.swift`, with the Mac's and Apple's services in `LocalVoice.swift`, `MacCallBrain.swift` and
`AppleCallBrain.swift`. A call connects from the app in the simulator. CallKit, audio and the typing sound
need testing on an iPhone, and the API key service hasn't placed a real call. Bots calling you (PushKit)
isn't built. The Mac's and Apple's services haven't been heard on a phone yet: see the end of
"Calls on the Mac and on this device".

## How Conduit does it

Research on `conduit_push` 0.134.4 and Hermes Desktop's voice client. The Conduit iPhone app's source isn't
available, so anything about its client side is inferred from the host code.

### It's GPT-Live, not the Realtime API

The voice agent runs on OpenAI's GPT-Live API in **client delegation** mode. The model gets no function
tools, and `response.create` is refused. It decides by itself when a request needs the backend, then
raises a delegation event. The client does the work and feeds results back as speakable context.

| Stage | How it works |
|---|---|
| Connect | The phone makes a WebRTC offer and posts it to the host. The host exchanges it with OpenAI and returns only the answer, so the credential never reaches the phone |
| Media | Audio runs straight between phone and OpenAI, not through the host |
| Session | `{model, instructions, audio.output.voice, delegation: {type: "client"}}`, plus any history |
| Handoff | A delegation event on the `oai-events` data channel |
| Job | The client starts a Hermes turn with a wrapper prompt |
| Result | Sent back as speakable context, which the model paraphrases aloud |
| End | `session.close`, then `session.closed` with usage |

There are two ways to reach GPT-Live, with no fallback between them:

| | API key | ChatGPT subscription |
|---|---|---|
| Endpoint | `POST {base}/live/sessions` | `chatgpt.com/backend-api/codex/realtime/calls` |
| Model, voice | `gpt-live-1.2`, `marin` | `gpt-live-1.1-codex`, `cove` |
| Handoff event | `session.delegation.created`, with no wording | `delegation.created` |
| What was heard | `session.input_transcript.delta` | `input_transcript.added` |
| Spoken result | `session.commentary.append`, `delegation_id` null outside a job | `delegation.context.append`, channel `speakable` |
| Cost | $0.05 per minute of session time (standby, unused here, is $0.02) | No per-minute charge on a key |
| Risk | Public API | Looks like a private backend, and its terms for third-party use are unknown |

### Why it speaks a summary

There's no summarizer. Three things combine:

1. **The bot is told to write for speech.** The job wrapper asks it to end with "a plain-language summary
   that can be read aloud". Desktop's note says to keep it to a few sentences, with no markdown, and not
   to claim success early.
2. **Results are cut down.** The host clips results to 6,000 characters, and a documented stand-in for the
   phone sends at most three 500-byte chunks.
3. **The voice model paraphrases** whatever it receives.

The full output stays in the job's Hermes chat.

### What it does while waiting

Almost nothing. There's no filler speech, hold sound or periodic update on the host. The voice agent says
it's checking, then goes quiet. Desktop has one useful piece: it quietly tells the voice model what the
bot is doing ("Hermes is working: <tool>. Not done yet."), so it can answer if you ask. That's the gap
this design closes.

### Voices

The services use different voices, and they aren't interchangeable.

| Service | Voices |
|---|---|
| Codex subscription | arbor, breeze, cove, ember, glimmer, juniper, maple, sol, spruce, vale |
| API key | marin, cedar, quartz, ripple, vesper, willow, stone, gleam, meridian, bossa, tempo, beacon, delta, cinder |

The subscription list was found by testing: each started a call and produced speech. Its session creation
accepts any name, but a voice outside the list gives a call that connects and stays silent, so the bridge
refuses those. The API list comes from Hermes and is untested here.

### Also worth keeping

- **Barge-in:** GPT-Live is full duplex and handles interruptions itself.
- **The bot's name comes first and last.** A tester's call on GPT-Live answered "I'm ChatGPT". Both services
  got the same instructions, and nothing in them settled the name: Hermes's persona opens "You are Hermes", the
  app's briefing named the bot once in passing, and GPT-Live has a name of its own that a local model doesn't.
  Since 0.34.3 the bridge opens every bot's call with its name and that it isn't ChatGPT or Hermes, renames
  the persona's first line, and repeats the name at the end (`named_instructions`). It may still say which
  service carries its voice when someone really asks. The name is read from the app's briefing
  (`call_name`), or is the bot's title on the computer. Still answered "ChatGPT" on a GPT-Live call in
  November 2026. Measured on the Mac the same day: a bot's call instructions were about 9,000 characters, with
  the name first and last and its soul, caller memory, work memory and recent chat between, so the bridge sends
  them. On the subscription the context arrives and the
  name doesn't win: two calls from the phone opened by picking up the recent chat ("We were just talking about
  that Zoom installer issue") and then answered "I'm ChatGPT, a voice-first way to turn ideas and work into
  progress", the service's own persona. They also spoke first, against the silent-open rule. So its own
  system prompt outranks the instructions it's sent. It never echoes them back either: `session.started`
  holds only short fields and `session.context.appended` only timing (logged by Hermit Dev,
  `scripts/dev.sh voice`, as field names, lengths and section markers, never words). The API-key service is
  untested, since this Mac has no key.
- **A call a bot starts carries what it wrote.** On 20 November 2026 the morning brief rang on the
  subscription, and the brief was already written, a second before the ring. The call opened "Calling with a
  quick brief: markets are a touch firmer pre-open…", which was invented, then said "Pulling that together
  now" and went quiet while the bot researched it again. The call's opening line gave only the reason
  ("Morning brief"), and the brief sat at the end of the instructions as background marked "Don't read it
  out", under a persona the service ranks below its own. Since 0.54.1 the ring's push carries the finished
  reply (`ring_said`, up to 3,500 bytes, inside Apple's 5 KB VoIP limit), and the app hands it over as the
  opening speakable text (`CallSession.opening`), the channel GPT-Live does follow, with word to tell it now
  and look nothing up. OpenAI's GPT-Live guide limits each piece of text sent during a call to 500 tokens, so a long brief goes in parts of at most 1,400 characters, split between sentences (`CallSession.pieces`). Handed the whole brief at once, the voice took about 13 seconds to say its first word, so since 0.54.2 a short greeting goes first on its own ("Hi, this is a bot calling with your morning brief."), naming the routine the ring now carries, and the brief follows. The same goes for a call the owner makes: its opening text (`CallSession.answering`) names the bot, says it isn't ChatGPT, gives the exact greeting ("Hi, it's Family.") and carries the end of the chat, up to 1,000 characters, all in one piece so nothing in the background is answered as a turn of its own. Whether that holds the name past the greeting on GPT-Live is still to be measured.
- **Corrections:** new instructions redirect running work instead of starting over.
- **Stop:** Desktop detects "stop" from the transcript, because the model just goes quiet and never
  delegates it.
- **Silent open:** a rule stops the model speaking first, and briefings go in the instructions, because
  context sent later gets answered aloud.
- **Limits:** a 20-minute call cap, 5 jobs per call, 3 running at once.

Conduit's plugin and Hermes are both MIT licensed, so reuse needs their copyright notices kept. MIT doesn't
cover OpenAI's terms.

## Design for this app

```mermaid
sequenceDiagram
    participant You
    participant App as iPhone app
    participant Live as GPT-Live
    participant Mac as Mac bridge
    participant Bot as Hermes bot

    App->>Mac: WebRTC offer
    Mac->>Live: Exchange using the Mac's credential
    Mac-->>App: WebRTC answer
    You->>Live: "Check my inbox"
    Live->>App: Delegation event
    App->>Mac: Start the turn
    Mac->>Bot: Turn in Bot Chat
    App->>You: Quiet typing starts
    Bot-->>Mac: Live steps
    Mac-->>App: Steps
    App->>Live: Periodic update as speakable context
    Live->>You: "Still on it, going through your inbox now"
    Bot-->>App: Finished, with a spoken summary
    App->>You: Typing stops
    App->>Live: Summary as speakable context
    Live->>You: "Two replies came in. Natalie accepted Monday."
```

### Decisions

- **Same chat, not side jobs.** Conduit starts a new chat per job. Calls here should run in the bot's Bot
  Chat, so the call and the full output land in the history you already read.
- **A voice marker on turns.** The app's invisible marker has a second form for calls. The plugin's hook
  then adds voice rules: finish with a short spoken summary, no markdown, no claiming success early.
- **Summary only.** The app sends the voice agent only the spoken summary, and the full reply stays in
  chat. It's capped as a safety net, in case a bot ignores the rule.
- **The bridge holds the credential.** `POST /voice/session` does the WebRTC exchange, so the phone never
  gets a Codex token or an OpenAI key.
- **Both services, chosen in Settings.** Codex subscription uses Hermes's own Codex sign-in, and API key
  uses a key saved on the Mac. A failure on one never falls back to the other, so a call can't silently
  start billing a different account.
- **Quiet progress, always.** Every step goes to the voice agent as non-spoken context, so "what are you
  doing?" gets a real answer at any time.

### Periodic updates

| Rule | Value, to be tuned by ear |
|---|---|
| First update | About 12 seconds after a job starts |
| Later updates | Every 20 to 25 seconds, stretching to 40 on long jobs |
| Skip when | The agent is speaking, or you spoke in the last 4 seconds |
| Content | The latest real step, using the same one-line status text as chat |
| Variety | Rotating wording, and never the same line twice in a row |
| If a step is unknown | Only "Still working on it". It must never invent progress |

### Typing sound

- Played by the app, never through the model, so it costs nothing and adds no latency.
- A synthesized loop of soft, irregular keystrokes at very low volume, with a Settings toggle.
- Starts about 1.5 seconds after a job begins, so quick answers stay silent.
- Fades in and out, and ducks whenever the agent speaks or you start talking.
- Must be routed so echo cancellation removes it, or the model will hear it as your voice.

### CallKit

| Direction | How |
|---|---|
| You call a bot | `CXStartCallAction` when you tap voice. It shows as a real call with the system call UI, and works from the Lock Screen and in Recents |
| A bot calls you | A VoIP push through PushKit, reported to CallKit immediately, as iOS requires. Rings need a VoIP push topic, sent by the bridge with your own APNs key |
| Audio | CallKit activates the audio session, and the app starts audio only in `didActivate` |
| Controls | Mute, hold and end map to the WebRTC audio track and `session.close` |
| Interruptions | A real incoming call follows normal CallKit rules, and audio routes like a phone call |

A call can also start from the **Call Bot** shortcut, in the Shortcuts app, on the Home Screen or by voice
("Talk to Family in Hermit"). It opens the bot's chat and starts the same CallKit call once the chat has
loaded. The phone has to be unlocked, since the call starts in the app. Siri keeps the word "call" for
phone calls of its own kind, so the phrases don't use it.

WebRTC comes from [stasel/WebRTC](https://github.com/stasel/WebRTC), the app's only third-party dependency.
`scripts/fetch-webrtc.sh` downloads it and verifies its checksum. Xcode's package resolver hung on it, and
it's too large for git.

## Calls on the Mac and on this device

Two more services carry a call the same way GPT-Live does, chosen beside it in Settings, Voice:

| | Hermes on your Mac | Apple on this iPhone |
|---|---|---|
| Hearing | Hermes's own speech-to-text (`transcribe_audio`), here Parakeet on oMLX | `SpeechAnalyzer` with `SpeechTranscriber`, on the device |
| Talking | A model from Hermes's own providers, picked in Settings. Default `omlx/Qwen3.5-4B-4bit` | Apple's on-device model (`FoundationModels`) |
| Speaking | Hermes's own voice (`text_to_speech_tool`), here Kokoro on oMLX, sent back as AAC | `AVSpeechSynthesizer`, the best installed voice |
| Needs | Bridge 0.34, Calls on the Mac on in Settings, under Voice | iOS 26 and Apple Intelligence turned on |

**Not dictation.** The owner's rule was "no straight dictation, no straight readback". Between hearing and
speaking sits a small model with one tool, `delegate(request)`. It answers greetings, small talk, "can you
hear me" and "say that again" itself, in a sentence or two. Anything to do, check, find or remember, and any
question that needs facts, goes to `delegate`, and it says briefly that it's checking. Progress and the bot's
summary reach it as `[Update]` messages, which it puts into its own words. Its rules are Hermes's
`LIVE_PERSONA` plus `FRONT_RULES` in the bridge (`CallRules.device` on the phone, shorter, for Apple's
4,096-token window). The rest of a call is shared with GPT-Live: CallKit, the call bar, the job in Bot Chat
with `BusySend.forVoice`, progress updates and their rules, the typing sound, approvals, the transcript and
the 30-minute cap.

```mermaid
sequenceDiagram
    participant You
    participant App as iPhone app
    participant Mac as Mac bridge
    participant Bot as Hermes bot

    App->>Mac: /voice/local/start (warms the model and the voice)
    App->>Mac: /voice/local/say "the caller just connected"
    Mac-->>App: "Hi, what can I do for you?" as sound
    You->>App: "Can you check whether Natalie replied?"
    Note over App: Quiet for 0.8 s: the utterance is over
    App->>Mac: /voice/local/turn (16 kHz WAV)
    Mac-->>App: heard, "On it, one moment.", delegate: "Check whether Natalie replied"
    App->>Bot: Turn in Bot Chat
    App->>Mac: /voice/local/say "Progress update: reading your inbox"
    Mac-->>App: "Still going through your inbox."
    Bot-->>App: Finished, with a spoken summary
    App->>Mac: /voice/local/say "The job is done: ..."
    Mac-->>App: "Natalie replied at 3:40 and can do Monday at 10."
```

### Decisions

- **The device finds the end of a sentence.** `UtteranceDetector` starts an utterance after 0.12 s of voice
  above the room's learned noise floor and ends it after 0.8 s of quiet. With Apple's service it also waits
  until words have arrived and stopped changing. Under 0.3 s of voice is dropped as a click. A sentence is
  cut at 30 s.
- **The levels come from a real iPhone, not a recording.** Dictating (`.measurement` mode), the phone gave a
  room of about 0.005 and speech of 0.01 to 0.03, where generated speech in the simulator gave 0.05 and up.
  The first bar (0.012, or three times the room) was rarely crossed, and speech under it was learned as the
  room, which raised the bar to 0.033 mid-dictation. Now the bar to start is 0.008 or 2.5 times the room,
  a lower one (0.005 or 1.8 times) holds once speech has begun so the soft parts of words still count, and
  the room's level follows quiet down within a second but rises over half a minute.
- **Talk over the Mac's voice and it stops.** On an iPhone or iPad the listener turns on voice processing
  and plays the reply through its own engine (`CallListener.play`), which is the only playback that
  processing takes out of the microphone. While the voice plays it listens with a higher bar (0.03, held
  0.3 s) and learns nothing about the room. Measured on the phone's speaker: what was left of the voice
  stayed under 0.005, and the caller's speech came in at 0.18 to 0.26. Speech over the voice stops it, and
  what the caller says is the next turn. A tap on the call bar still does the same.
- **Keep talking while it thinks.** The Mac's service goes on listening while an answer is on its way. More
  words drop the stale answer and become the next turn; a job's result that was being put into words is
  queued again. An answer that arrives while the caller is mid-word waits, and is said if that turns out to
  be a cough. The Mac keeps both turns in the conversation either way.
- **Where it still pauses instead.** Apple's service, the simulator, the Mac app, and anything said by the
  speech synthesizer (such as "Sorry, I missed that") aren't played through the engine, so listening pauses
  until 0.25 s after the voice finishes, and a tap interrupts. The typing sound still plays while the caller
  can talk, at very low volume, with voice processing told to turn other audio down as little as it can.
- **A stretch with no words isn't a failure.** The owner heard calls break into the device's own voice
  mid-conversation. Parakeet runs as a command, and a command that hears no words writes nothing, which
  Hermes reports as an error. The bridge passed that on, so a cough or a breath ended the turn in "Sorry, I
  missed that", spoken by the phone because the Mac had just failed (eleven times on 2026-11-12, in pairs,
  and noise or silence sent to `/dictation` reproduced it). In dictation the same thing stopped the
  dictation. Since 0.34.5 `hear_on_mac` returns nothing heard for that error (`NOTHING_HEARD`), a call goes
  on listening and dictation adds nothing. A command that's really broken fails another way and still says so.
- **One miss is passed over in silence.** When a turn does fail, the call goes back to listening without a
  word, the second miss in a row is said aloud by the device, and the third ends the call (it was said at
  one and ended at two). A result that was being put into words when a turn failed is asked for again.
- **The engine restarts when the sound moves.** `AVAudioEngine` stops itself on a route change (speaker,
  AirPods). The listener reinstalls its tap and starts again, and a voice that was playing is reported
  finished. The speaker is chosen before the microphone starts, since choosing it after caused one restart
  on every call (it still restarts once at the start, measured, and recovers in 0.2 s).
- **The Mac's voice is raised on the device.** Hermes's Kokoro voice arrived at a peak of -9 dB and a mean of
  -27 dB, which on a call's speaker sounded like an earpiece. `SpeechSound` brings the spoken parts to a
  level of 0.25 (a gain of about 3.5 on that voice), capped at 8 times, with loud moments eased off above
  0.7 instead of clipped. Raising by the peak alone left a reply with one sharp sound at 1.2 times.
- **One worker on the Mac.** Hermes's speech tools load in a Python that stays running between turns
  (`VoiceWorker`), so a turn doesn't pay for starting one. It's stopped after 10 quiet minutes.
- **Warm while connecting.** oMLX unloads a model after 15 idle minutes, and a cold load took about 20 s.
  `/voice/local/start` has Hermes's voice say "Hello." and hear it back, which loads both. The model is
  loaded by the app's greeting cue, which comes straight after: a separate warm-up request at the same
  moment made both read the 12,000-character instructions at once, and the greeting took 4.4 s. Alone it
  took 1.9 s. After that oMLX reuses the instructions' prefix, so a turn doesn't re-read the bot's
  background. A model oMLX has unloaded still costs its load time on the greeting.
- **A garbled tool call is still a handover.** With some instructions, oMLX refused about two in three
  answers from the 4B model as an `invalid_tool_call`. `delegate` is its only tool, so the bridge treats that
  as handing over what the caller said. On an update it asks again without the tool.
- **Examples in prose.** Rules that showed calls as `delegate("...")` made the 4B model copy that form and
  break its own tool calls. The examples now list requests in plain words.
- **Nothing configured twice.** The Mac's service uses Hermes's own speech-to-text, voice and
  OpenAI-compatible providers (`custom_providers` in `config.yaml`), with keys read from where Hermes keeps
  them. A key is never sent to the phone, logged or returned.
- **No fallbacks between services.** If Apple's model can't run here (no Apple Intelligence, an older iOS,
  a device that can't), Settings says why and won't select it, and a call refuses to start. It never falls
  back to plain dictation and readback.
- **State on the Mac.** Each call keeps its conversation on the bridge, at most 4 calls, 40 messages each,
  dropped after 35 minutes or 10 idle minutes. A call is reached only by its random id with a key that opens
  its bot.

### Measured on the owner's Mac

M5 Pro, oMLX with Parakeet, Kokoro and Qwen3.5-4B, through this tree's bridge on a spare port, with the
caller's audio made by Hermes's own voice and sent as the app sends it:

| Step | Time |
|---|---|
| Hearing a short sentence | 0.12 to 0.13 s |
| The model's answer, with a bot's real background (12,000 characters) | 0.29 to 0.52 s |
| Speaking it, with the AAC conversion | 0.24 to 0.38 s |
| A whole turn on the bridge | 0.49 to 0.89 s |
| The greeting, the first thing the model reads the instructions for | 1.9 s |

Add the 0.8 s the phone waits to be sure you've stopped, and the network both ways. On 30 single requests the
model handed over every request that needed the bot (mail, calendar, a reminder, the weather, a package, a
booking) and answered every greeting and "can you hear me" itself. It answered "What's the capital of
Australia?" itself, which GPT-Live may well do too.

### Tested so far, and what needs the phone

- Bridge: 19 new tests (`LocalCallTests`, `VoiceWorkerTests`, the `macCalls` switch), and the whole pipeline
  against the real oMLX models through a bridge on a spare port: start, greeting, two spoken turns as WAV,
  progress, the result, end, and the refusals.
- App: unit tests for finding where a sentence ends, the WAV, the Mac's answer, and `LocalVoice`'s order of
  events, waiting updates, a tap while thinking and two failures in a row, with a stand-in brain. The app
  builds for iOS and Mac Catalyst with no new warnings.
- Simulator (no microphone, `HERMES_CALL=nomic`): Settings lists the four services, the Mac's three models,
  and Apple's service greyed out with its reason. A call on the Mac's service connected through a bridge on
  a spare port, and the Mac greeted from a bot's real chat. Nobody could hear it or talk back.
- Apple's service has never run. The simulator reports the on-device model available but not
  `SpeechTranscriber`.
- On the owner's iPhone (2026-11-12, Hermit Dev, the Mac's service with `claude-sonnet-5-5` through Hermes):
  calls connect under CallKit, hear and answer in 1.5 to 2.3 s a turn, play at a full level on the speaker,
  stop when talked over, and hand work to the bot. The owner: "perfect".
- Still only the phone can show: AirPods and switching routes mid-call, the typing sound under voice
  processing, Apple's service, its model and its delegate tool.

## Risks to test first

1. **GPT-Live access:** confirmed on the Codex subscription, and on an API key with test calls from a Mac
   (2026-12-28): the service names `gpt-live-1.2` back, a handoff and its spoken result work, and so does an opening
   line. The subscription takes any model name, even a made-up one, and never says which answered. It refuses 1.2's
   `speech_eagerness`, and couldn't see a picture 1.2 described on a key, so it isn't known to run 1.2.
   `gpt-live-1` shuts down for API keys on 2027-06-01.
2. **Updates during a job:** confirmed on the subscription. A `delegation.context.append` sent mid-job was
   paraphrased aloud ("Yep, still going through it"), and a later append still delivered the final result.
3. **Idle timeout:** a call stayed connected through 130 seconds of silence. The real limit is still
   unknown, but it's beyond that.
4. **Echo:** the typing loop must not trigger the agent's speech detection.
5. **Approvals on a call:** the bridge now delivers approvals, but how a call should present one is still
   to be designed.
6. **Cost:** at $0.05 per minute, a 10-minute call costs about $0.50 plus the bot's own usage.

## Remaining work

1. Tune update timing and typing volume by ear. A full call worked on an iPhone with the Codex subscription.
2. Incoming calls through PushKit.
3. Starting a call from a locked phone, which needs the call to run without its chat screen.
4. Siri's own "Call Family in Hermit", which needs Siri's calling support and its entitlement.
5. Apple's service on a phone, and talking over it: its speech comes from the synthesizer, which would have
   to be written into buffers and played through the listener's engine.

Done since this was written: call transcripts are saved on the Mac and shown in the chat as a "Voice chat"
line, a speaker button switches the route, calls work in the Mac app with its own microphone prompt in
place of CallKit, and `CallAddresses` offers each of the call service's addresses a second time in the form
an IPv6-only mobile network can reach. From bridge 0.33.3 a phone that holds its own device key can
place calls: the bridge takes the bot the app names, where it used to refuse every such call as switched off.

## The conversation model can be any model Hermes uses

The first build offered only Hermes's OpenAI-style servers that list their models, which on the owner's
Mac meant the three on oMLX. Hearing and speaking on the Mac never required thinking there too, so the list
now also has Hermes's default model and every model a bot runs on or falls back to. Those ids start with
`hermes:` and are asked through Hermes's own `call_llm` in the voice worker, so any provider Hermes is
signed in to works.

- Measured on six turns of one call: the local Qwen 4B took 0.2 to 0.7 s a turn, `claude-sonnet-5-5` 0.8 to
  2.3 s. Sonnet handed "What's the capital of Australia?" to the bot, where Qwen answered it itself.
- Hermes hands Anthropic's tool calls back as `mcp__delegate`. The worker keeps the part after the last
  `__`, or no hand-off was ever recognised and the call answered with silence.
- The worker runs with `HERMES_DISABLE_LAZY_INSTALLS=1`. `hermes_env()` drops that flag on purpose for
  `hermes` commands, and without it importing Hermes's model code restarted the worker under a Python with
  none of its packages.
- Hermes skips a provider it has marked unhealthy and answers from a fallback without saying so. On
  2026-11-12 `glm-5.3-flash` on ollama-cloud was marked that way for a payment error, and its answers on
  the test call were Sonnet's.
