# Claude Tracker

A tiny macOS menu bar app (no Dock icon) that shows how many Claude Code tokens you've used, in total, forever. It just sits in your menu bar and the number keeps going up.

![menu bar](https://img.shields.io/badge/platform-macOS-lightgrey)

## Is this safe to run?

Yes. Nothing prebuilt is downloaded and nothing is hidden -- it's a set of short Swift files and a few shell scripts, all listed below, all readable. `./install.sh` compiles that source on your own Mac with Apple's Swift compiler (from Xcode's Command Line Tools), so the app you run is built from exactly the code you can read here.

By default it never connects to the internet or sends your data anywhere. The only things it touches are:

- Usage data your AI coding tools already keep on your own Mac, only for the tools you turn on:
  - **Claude Code:** its logs in `~/.claude/projects/`; for the Active Sessions tab's Plugins list, also your plugin settings (`~/.claude/settings.json` and an open project's `.claude/settings.json` / `settings.local.json`), `~/.claude/plugins/installed_plugins.json`, and each enabled plugin's own folder (to see which skills, agents, hooks and MCP servers it has)
  - **Codex:** its session logs in `~/.codex/sessions/`
  - **Mesh Router** — Choose Tracking → Mesh Router for desktop usage from enabled Claude Code and Codex tools. The tracker matches session IDs in `~/Library/Application Support/tokencount/events/` to default CLI logs and includes extra account logs under `tokencount/accounts/<account UUID>/`. This view is a subset of All AIs. Extra accounts do not set your main account’s limits. Direct API calls without CLI logs are excluded.
  - **opencode:** its database at `~/.local/share/opencode/opencode.db`, opened read-only
  - **Gemini CLI:** its saved chat sessions in `~/.gemini/tmp/<project>/chats/` (and each project's `.project_root` file, for the folder name)

  From these it reads only token counts, which model was used (and the effort level it ran at, such as medium or high), when, and which project folder, plus, for open Claude Code sessions, which plugin skills, agents, hooks and MCP tools ran and when, (for the Live tab) each chat's title and whether Claude is busy or idle, and (for opencode BYOK) which provider API key is configured and its model catalog and token limits (keys are never saved to `state.json` or logs). It skips your prompts, code and replies.
- `launchctl`, macOS's own built-in tool, only to turn its "start at login" setting on or off
- `/usr/bin/security`, macOS's own Keychain tool, only for the Claude Code sign-in, API keys and Leaderboard token described below -- as before, the app reaches your Keychain only through this tool

**There are three exceptions.** One is on by default: if you track Claude Code, the app asks Anthropic for your plan's limit percentages (see [Usage limits and alerts](#usage-limits-and-alerts)); turn off **Percentages from Anthropic** in Settings to stop it. Two are opt-in: an API key you add for an AI provider (see [OpenAI, DeepSeek, Kimi and other AI companies](#openai-deepseek-kimi-and-other-ai-companies)), and the Leaderboard (Beta) feature. Clicking **Check for Updates** also contacts GitHub, only when you click it (see [Updating](#quick-start)).

**The Leaderboard (Beta) is entirely opt-in** -- its tab is hidden until you turn on **Show Leaderboard (Beta)** in Settings, and nothing below happens unless you then click "Set Up Leaderboard" yourself. See the [Leaderboard (Beta)](#leaderboard-beta) section for exactly what that does.

## Quick start

1. Open Terminal and paste this in, one line at a time:
   ```bash
   git clone https://github.com/raymondtian30/claude-tracker.git
   cd claude-tracker
   ./install.sh
   ```
2. Look at your menu bar (top right of your screen). You'll see a 🪙 icon with a number next to it.

That's it. It now also starts automatically every time you log in, and **Claude Tracker** is in your Applications folder (Finder, Launchpad and Spotlight) if you ever quit it and want it back. Opening it while it's already running just opens its panel.

The app in Applications holds its own data: your totals (`state.json`) and friends list (`friends.json`) live in `~/Library/Application Support/Claude Tracker/`, so it doesn't matter where this folder is, or whether it is still there. You can move, rename or delete it. The first time 3.3.0 starts it copies your totals over from the folder it was built in (it finds that folder again if it was moved: where it was last, then your Spotlight index and the usual places for code), and leaves the old files where they were. A copy built into any other folder (a test build) keeps its data beside its code, so it never touches the installed app's.

**Updating:** click **Check for Updates** under About in Settings. If GitHub has newer releases, it lists each one with what's new and asks whether to update. Click **Update** and the app downloads the newest into its own copy of the code (`~/Library/Application Support/Claude Tracker/source`, cloned from GitHub the first time), recompiles itself and restarts; **Not Now** changes nothing. Your settings and totals are in `state.json` and `friends.json` next to it, which updates never touch. It won't update a copy whose code has been changed or that's on a branch other than `master`, and it checks that Swift 5.9 or newer is installed before changing anything. This is the only time the app contacts GitHub besides the opt-in Leaderboard.

**Coming from 2.5.0 (the Python version):** Check for Updates works as usual and rebuilds the app in Swift. If this Mac can't compile it (no Command Line Tools, or macOS older than 13), the update puts this folder back on 2.5.0 and your app keeps working; install the Command Line Tools and click Check for Updates again.

If step 1 says Swift isn't found, install Xcode's Command Line Tools (free from Apple, no full Xcode needed) and run `./install.sh` again:

```bash
xcode-select --install
```

## What you'll see when you click the icon

The first time you open it, it asks which AI tools you use (Claude Code, Codex, opencode, Gemini CLI -- only the ones found on your Mac are listed) and tracks only those. If you track more than one, a dropdown at the top picks which tool you're looking at, and the menu bar and the top of the panel show that tool's icon (taken from its app or editor extension already on your Mac; the coin if none is found, and in the combined view); pick **All AIs** in that dropdown to see every tool you track added up, grouped by model.

**Track a single model in the menu bar.** Open **Models → Menu bar** and pick a model ID. The menu bar shows its provider’s logo and the count for that model in your current Tracking view. Hover over the logo to see the model ID. The choice is saved separately for each view and follows the Lifetime, Today or Icon only setting. Choose **All models** to restore the view’s total. If the provider is unknown, the view keeps its usual icon. Provider logos are bundled with the app (see [icon credits](Resources/Providers/SOURCES.txt)).

A panel opens with a row of tabs along the top. It always opens on **Overview**; click an icon to switch tabs:

- **Overview** -- today's and lifetime totals, a chart of today's usage by hour (**1d**), the last three days by hour (**3d**, 72 bars), the last 7, 14 or 30 days (**7d**, **14d**, **30d**), **All** your history, or a **Custom** range (pick it above the chart; long ranges are grouped, for example by week, so they stay readable; move the pointer over the chart to see the hour, day or group's tokens). **Custom** opens a popup with two calendars side by side, **From** and **To**, so both dates are in view; the days between them are tinted in both, and days with no data (before your first usage, or in the future) can't be picked. Nothing changes until you click the big **Apply** button; **Cancel** or `Esc` leaves the range as it was. **Change dates** under the chart opens the popup again, and yesterday / last 7 days / this month / your biggest day
- **Token Types** -- today's and lifetime tokens split into input, output, cache write and cache read, each with a bar showing its share
- **Models** -- today's and lifetime tokens per model (Opus, Sonnet, Haiku...), split by effort level where the tool records it, for example "Sonnet 5.5 (High)" and "Sonnet 5.5 (Medium)" (history from before this was added shows as a plain model row, or as "(No effort recorded)" when that model also has effort rows). A **Show effort** switch at the top turns the split off to see one row per model. **Settings > Models > Sort model token usage by** orders the rows by token usage (the default) or by model, lowest tier first (Claude: Haiku, Sonnet, Opus, Mythos, Fable; models with no known tier come last). By token usage each effort row is placed by its own tokens, so "Opus 5.5 (Low)" can sit below another model; by model, a model's effort rows stay together. A model's tokens with no recorded effort show as "(No effort recorded)" beside its effort rows
- **Projects** -- every folder you used tokens in over the last 7 days, most first: the top 5, and the rest behind **Show more** (it opens short every time; usage in the home folder itself shows as its own "~" row). A subfolder's usage counts toward the project it is in, but folders that hold projects -- Desktop, Documents, Downloads and the other standard folders in your home folder, and the iCloud Drive root -- never take in the projects inside them: usage in one of those folders itself shows as its own row, for example "Downloads (folder itself)". Each row shows only the folder's name, with the full path as its tooltip; two folders with the same name also show their parent folder, for example "app · work"
- **Estimated API Cost** -- what your usage would cost at Anthropic's pay-as-you-go API prices. Just for fun: a Pro or Max subscription is flat-rate, so you aren't billed this. Prices live in `Sources/TrackerCore/Pricing.swift` and will drift over time.
- **Usage Limits** -- how much of your plan's limits you've used, and when to be notified (see [Usage limits and alerts](#usage-limits-and-alerts))
- **Subscriptions** -- the plan and account email from Codex's local sign-in or Claude Code's local account profile when available.
- **Active Sessions** -- two sections:
  - **Sessions:** a status list. The title says how many sessions there are, and a line under it counts them by state (for example "2 active · 1 waiting · 1 idle"). A process counts as a session only with positive evidence that someone is working in it: a Claude Code process counts when Claude Code's own record for it says it is an interactive session (this covers each chat in VS Code, which has no terminal); a Codex, Gemini CLI or opencode process counts when it has a terminal and isn't a server. Servers, helpers, background services and Codex chats inside the VS Code extension are not counted, and a note says how many processes were left out. Sessions of different tools are never merged, even in one folder, and a session's helper processes are part of it, not extra sessions. Each session has a colored dot and a colored tag on the right: green when it is working (**Active**), yellow when it is waiting on you for a question or permission (**Waiting**), red when it is stopped (**Idle**, **Paused**, or **Limit hit**), or an outline for **Unknown** (Codex, Gemini CLI and opencode don't say what they are doing). If your plan's **5-hour limit** (or its weekly limit for all models; a limit for one model, such as Opus, doesn't count) is hit, sessions that would read as running show **Limit hit** (red), "paused: 5-hour limit hit, resets 3:30 PM", until it resets. Every Claude Code session gets a card of its own, with the chat's own title (the one VS Code shows on the chat's tab; the folder's name stands in when there is none), where it runs (**VS Code** or **Terminal**), the folder and process number, its tokens, tags for the plugins running there (crossed out if that project turns a plugin off), and any **subagents** it is running right now. **Stop** pauses that process (nothing is lost; the card says so in orange and its button becomes **Resume**). **Quit** ends it, after an "Are you sure?" box: it asks Claude to quit and, if that is ignored for 3 seconds, force-quits it. Stop and Quit check that the process is still the one that was listed (its start time too), so a reused process number is never signalled. **Stop all**, **Quit all** and, when any is paused, **Resume all** are at the top. Claude Code **background agents** are listed in a **Background** card and are not counted. Until the first scan finishes the tab says "Looking for sessions…", never "0". The tab is redrawn after every scan while you look at it, and a scan also starts when you pick it. Each process is matched to its session through Claude Code's own record in `~/.claude/sessions` (only the session id, folder, kind, where it runs, start and update times, status and what it waits for are read; the `.key` files beside the records are never opened), and the title comes from the end of that session's log; nothing else in the log is shown. **Settings > Scanning > Session diagnostics** opens a report of why each process was or wasn't counted, with a Copy button; it shows program names, flag names and each session's project folder (with `~` for your home folder), never command-line values, prompts or chat titles; look it over before pasting it into a public issue.
  - **Plugins:** every Claude Code plugin you have enabled, how many open sessions run it, the last thing it did (ran a skill, started an agent, used an MCP tool, ran a hook, added context to your prompt) and how often today. Two installs of a plugin with the same name can't be told apart in the logs, so their activity is shown on the first one in your settings
- **Leaderboard (Beta · WIP)** (tab caption **Board**) -- hidden unless you turn it on in Settings; once on, it shows in every view, and its numbers are your Claude Code totals whichever view is open; see below, this one's still a work in progress

Text that is a little too wide for its place shrinks slightly to fit. A label, value, heading or card title that is still too long is cut off with "…" and gets a small **Read more** link under it (big numbers, tags and button titles only shrink). Clicking it shows the whole text under the item (and the link becomes **Show less**); nothing next to it moves. This works on every tab, in Settings, in the Show more window and on the welcome screen. Notes and warnings wrap onto more lines instead.

At the bottom: the date you started tracking, a **Settings** button that opens a separate Settings window (which AIs you use -- coding tools and providers; **Appearance** -- Auto, Light or Dark, where Auto follows macOS; what the menu bar shows -- lifetime total, today's total, or just the icon -- and its text size; the panel's grow/shrink **Animation** -- Off, Fast, Normal or Slow; how often to scan, and **Session diagnostics**; **Sort model token usage by** (Token usage or Model, low to high); start at login; the **Currency for prices** (US dollar, euro, pound and nine more; the Cost tab converts its dollar estimates at fixed, approximate rates built into the app, which don't follow the market); show the Leaderboard; and **About**, with a small About | Credits switch: About has the version and Check for Updates, Credits lists everyone who made the app) and **Quit**. Click anywhere outside the panel to close it.

### OpenAI, DeepSeek, Kimi and other AI companies

Turn on OpenAI, DeepSeek, Kimi, Google, Anthropic, xAI, Mistral, Qwen, Z.ai (GLM), MiniMax or any of the 25 providers listed below under **AI tools** in Settings (listed after your coding tools; the list shows 8 switches, the ones that are on always among them, and **Show more** for the rest) (all off by default) and each appears in the **Tracking** dropdown. The dropdown lists up to 7 AIs (counting **All AIs**, and always including the one you're tracking); with more, its last entry, **Show more…**, opens a window of every AI: the ones you track, then the ones that are off, where a click turns that AI on and tracks it. A provider view counts that company's models wherever they ran -- Claude Code, Codex, Gemini CLI or opencode -- using the tools' own exact token counts, so **no sign-in or key is needed**. The model name decides the company (`gpt-*`, `o3`, `codex-*` → OpenAI; `deepseek-*` → DeepSeek; `kimi-*`, `moonshot-*` → Kimi; `gemini-*`, `gemma-*` → Google; `claude-*` → Anthropic; `grok-*` → xAI; `mistral-*`, `codestral-*`, `devstral-*` → Mistral; `qwen-*`, `qwen3-*`, `qwq-*` → Qwen; `glm-*` → Z.ai; `minimax-*` → MiniMax). Amazon Bedrock IDs (`us.deepseek.r1-v1:0`, `meta.llama3-…`) count for the company before the dot, and Ollama tags (`mistral:7b`, `qwq:32b`) for the family before the colon. API keys are supported for OpenAI, DeepSeek and Kimi only, so e.g. Kimi via OpenRouter still counts as Kimi. While any provider is on, every tool found on your Mac is read (read-only), so Codex counts toward OpenAI even if the Codex view is off. **All AIs** adds up tools only, not provider views on top, so nothing is counted twice. Live Sessions isn't shown for providers, since a running session can't be tied to one company.

**25 additional model providers (35 total).** These are views of recognized model IDs in the four supported tools' local logs, including historical logs. They do not read these companies' websites or add billing APIs. Unknown IDs remain unclassified; when opencode's catalog lists a model under two different companies, the model name decides, and if the name doesn't say, the model is not counted for either. Hosting routes are not separate AIs, and provider totals are never added on top of tool totals. Publisher namespaces identify derivatives; generic hosting integrations do not establish authorship.

| Provider | Example model family / official publisher |
| --- | --- |
| Meta | [llama-3.3-70b](https://huggingface.co/meta-llama) |
| Microsoft | [phi-4](https://huggingface.co/microsoft) |
| Amazon | [amazon.nova-pro-v1:0](https://docs.aws.amazon.com/bedrock/latest/userguide/model-card-amazon-nova-pro.html) |
| NVIDIA | [nemotron-4-340b](https://huggingface.co/nvidia) |
| IBM | [granite-3.3-8b](https://huggingface.co/ibm-granite) |
| Cohere | [command-r-plus](https://huggingface.co/coherelabs) |
| AI21 Labs | [jamba-large-1.6](https://huggingface.co/ai21labs) |
| Perplexity | [sonar-pro](https://huggingface.co/perplexity-ai) |
| Allen Institute for AI | [olmo-2-0325-32b](https://huggingface.co/allenai) |
| Deep Cogito | [cogito-v1-preview-llama-70b](https://huggingface.co/deepcogito) |
| Nous Research | [hermes-3-llama-3.1-8b](https://huggingface.co/nousresearch) |
| Arcee AI | [arcee-blitz](https://huggingface.co/arcee-ai) |
| Liquid AI | [lfm2-1.2b](https://huggingface.co/liquidai) |
| Reka | [reka-core](https://docs.reka.ai/overview) |
| Inflection | [inflection_3_pi](https://github.com/Inflection-Ops/inflection-ai-cookbook) |
| Baidu | [ernie-4.5-21b](https://huggingface.co/baidu) |
| ByteDance | [seed-oss-36b](https://huggingface.co/bytedance-seed) |
| Tencent | [hunyuan-a13b](https://huggingface.co/tencent) |
| Xiaomi | [mimo-7b-rl](https://huggingface.co/xiaomimimo) |
| StepFun | [step3](https://huggingface.co/stepfun-ai) |
| Hugging Face | [smollm2-1.7b](https://huggingface.co/huggingfacetb) |
| Technology Innovation Institute | [falcon3-10b](https://huggingface.co/tiiuae) |
| Writer | [palmyra-fin-70b](https://huggingface.co/writer) |
| Upstage | [solar-10.7b](https://huggingface.co/upstage) |
| LG AI Research | [exaone-3.5-32b](https://huggingface.co/lgai-exaone) |

**Optional API key, for usage from outside this Mac.** Turning a provider on never asks for a key. If you want usage from other computers or the website too, use **Add API Key** in the "Whole account (optional)" card at the bottom of that provider's Home tab; it then shows what the provider's own API reports (and Replace/Remove Key live in that card):

| Provider | Key | Shows |
|---|---|---|
| OpenAI | admin key (`sk-admin-…`, from Settings → Admin keys) | daily tokens per model and billed cost, last 30 days |
| Kimi | admin key (`sk-admin-…`, `billing:read`) | daily tokens per model, balance, total spent |
| Kimi | ordinary API key | balance |
| DeepSeek | API key | balance (DeepSeek has no usage-history API) |

If an AI's usage can't be seen -- none of your tools have used its models yet, a key only gives a balance, a key is rejected, or its data can't be read or reached -- an orange warning saying why sits at the top of every tab when you pick it from the dropdown. These account numbers are shown in their own card and never added to the local totals, since the two overlap. Numbers refresh every 15 minutes; if a refresh fails, the last good numbers stay with the error shown under them.

**How keys are kept private:** a key is stored only in your **macOS Keychain**, written through `security -i` on standard input so it never appears in a process list. It's never written to `state.json`, any log or this repo. It's sent only over HTTPS, only to that provider's own API (`api.openai.com`, `api.deepseek.com`, or `api.moonshot.ai` / `api.moonshot.cn`), and redirects aren't followed. **Remove Key** deletes it from the Keychain. Only usage numbers and balances are requested.

### Subscriptions

The **Subscriptions** tab reads Codex's plan and email from its local sign-in, and Claude Code's email and recognized plan type from its local account profile. It checks when the app starts, when the panel opens, and every five seconds while it runs. A Plus-to-Pro change appears as soon as Codex refreshes that sign-in. The tracker does not renew either tool's sign-in or contact a billing service. Until a tool updates its local account data, the tab shows the plan it last saved there.

You can set an email by hand when a tool does not supply one; it is saved in the local `state.json`, and sign-in tokens are never saved there. The tab no longer has a payment card line: a card ending saved by an earlier version is deleted from `state.json` the next time the app starts.

### Usage limits and alerts

The **Limits** tab shows how much of each plan limit you've used, and the app can notify you when you get near one. Everything is in one **Limits** card with a part for every AI you track, even one with no session running: in **All AIs** each AI has its own heading (and its bars name only the window, such as "5-hour"); in one AI's view the card shows just that AI. An AI with nothing to show says **No data** (Claude Code says **Loading…** until Anthropic's first answer arrives). Only the limits your plan has are shown. Each limit is named after its tool and window, for example "Codex (Monthly)" or "Claude Code (Weekly, Opus)", on its bar (under an All AIs heading the bar shows only the window) and in its notification; when it resets is a small line under the bar.

When there are no new numbers, the last ones stay, with a small note such as "Last updated 2 hr ago, so this may be out of date.": for Claude Code when the latest fetch failed or the numbers are over 15 minutes old; for Codex when its last record is over an hour old (Codex writes one only when you use it) or a window has reset since; for a provider when its last refresh failed or is over 45 minutes old. Claude Code's old percentages are only shown: they never send a notification or mark a Live session as held by a limit. After signing out of Claude Code, or signing in with another account, the old percentages are dropped.

- **Claude Code:** the 5-hour and weekly limits (and the weekly Opus or Sonnet limit, or a model-specific weekly limit such as Fable, if your plan has one). Any other limit Anthropic adds later shows up on the next refresh, named as Anthropic names it, without an app update, as percentages, refreshed every 5 minutes. Claude Code doesn't save these on your Mac, so the app asks Anthropic for them the same way Claude Code's own `/usage` does: it reads Claude Code's saved sign-in from your **macOS Keychain** and sends it over HTTPS only to `api.anthropic.com`, without following redirects. The sign-in is never copied into `state.json` or any log, and the app never renews it (renewing could sign Claude Code out) -- if it has expired, open Claude Code and it renews itself. Without a connection the last percentages stay, with "Couldn't reach server. Percentage unavailable." and the "Last updated…" note under them, and are replaced on the next refresh once you're back online. Turn off **Percentages from Anthropic** in Settings (under General) to stop asking; the tab then shows only limits Claude Code has logged as reached. This uses an endpoint Anthropic hasn't documented, so if it changes, the bars say the percentage is unavailable.
- **Codex:** saves its plan's limits in its own logs -- percent used, the window and when it resets -- so those are shown as Codex recorded them. Codex also logs records for other meters with no windows; those are skipped, so they never hide the plan's numbers. Which windows you see depends on your plan: the free plan has one 30-day window (shown as Monthly), paid plans a 5-hour and a weekly one.
- **opencode and providers:** the API keys opencode has (and keys added in Claude Tracker) with the balance and rate rows fetched with them, and the context and output token limits of the models you use. In All AIs a provider you also track on its own shows these under its own heading, not opencode's.
- **Notifications:** the **Notifications** card in the Limits tab -- on by default at **75%**. Under **When usage reaches**, turn on as many percentages as you like (for example 75% and 90%), and there's a switch for each limit window your tool has. Each limit notifies once when it reaches each of those percentages, and again only after it has dropped back below (for example when its window resets). If usage jumps past several at once, you get one notification, not one for each. Nothing repeats at launch: a limit that was already over a percentage when Claude Tracker started, or whose numbers couldn't be fetched for a moment (no network yet), doesn't notify again. **Send Test Alert** shows what one looks like. The first time, macOS asks whether Claude Tracker may send notifications; if you said no, the test alert offers to open System Settings so you can turn them on. If Claude Tracker's alert style is set to **None**, alerts go only to Notification Center without popping up; the test alert then says so and offers to open Claude Tracker's page in System Settings, where you can pick **Temporary** or **Persistent**. An alert names the percentage you picked, for example "usage reached 50%", even if Claude's number (fetched every 5 minutes) has moved a little past it, to 54%, by the time it is seen; a limit that is full says 100%.

### Leaderboard (Beta)

This is a genuine work in progress, not a finished feature -- treat it as rougher and less battle-tested than everything else in this app. It's also completely opt-in: its tab only appears after you turn on **Show Leaderboard (Beta)** in Settings, and until you click "Set Up Leaderboard," none of what follows happens, and the rest of the app (token counting, Active Sessions, etc.) works exactly the same with or without it.

Here is exactly what it does, in order, when you click "Set Up Leaderboard":

1. **It opens your browser** to a GitHub page that creates a Personal Access Token scoped *only* to the `gist` permission (nothing else on your GitHub account -- it cannot read your repos, emails, or anything beyond gists). You generate the token yourself on GitHub's own site.
2. **You paste that token into a prompt in the app.** The token is stored in your **macOS Keychain** (the same secure system macOS itself uses for saved passwords) -- never written to any file in this project, never logged, never leaves your Mac except as an authorization header sent directly to `api.github.com` over HTTPS.
3. **It creates one secret Gist on your own GitHub account** -- a single small JSON file containing only: the display name you typed in, your total token count, your token count from yesterday, and today's date. That's the entire payload. No logs, no message content, no file paths, no code ever leaves your machine.
4. **Once a day** (checked whenever the app does its normal scan, gated by date so it only actually runs once), it pushes your updated numbers to that same Gist, and separately fetches the Gist of every friend you've added, updating your local `friends.json`. You can also trigger both manually any time with "Push Update Now" / "Pull Latest Now."

**Adding a friend** ("Add Friend by Code") just means pasting in the ID of their Gist -- that ID is their "friend code." Reading a friend's Gist is a plain, unauthenticated read of a known URL; no token or permission exchange happens between you and them.

**Where things live locally:** your GitHub token is Keychain-only. Your Gist ID and display name are in `state.json`, in `~/Library/Application Support/Claude Tracker/`. Your friends' cached scores are in `friends.json`. All three are gitignored -- none of this is ever part of the git history of this project, and none of it is sent to any server other than `api.github.com`, which GitHub itself runs.

**Honest caveat:** since every person's own client reports its own numbers, there's no way for anyone to verify a score is real. This is an honor-system leaderboard for fun among friends, not a tamper-proof one -- which is exactly what the disclaimer inside the menu itself says.

## Uninstalling

```bash
./uninstall.sh
```

This removes it from starting at login and deletes **Claude Tracker** from your Applications folder. Your accumulated total (`state.json` in `~/Library/Application Support/Claude Tracker/`) is left on disk in case you reinstall later -- delete that folder yourself if you want to reset to zero.

## How it works

- Claude Code already writes a log of every message you send and receive to `~/.claude/projects/**/*.jsonl` on your own machine.
- Codex and opencode count tokens a bit differently (for example, Codex includes cached tokens in its input number). The app converts each into the same four types -- new input, output, cache write, cache read -- so the tools add up and compare consistently. Each tool's Overview also shows **new input + output**, which compares tools fairly since cache reads can dominate a total.
- This app reads those logs and adds up the tokens (input + output + cache) used in every message.
- It also files each message into a per-day bucket (by model, token type and project), which powers the breakdown, history and cost menus. The first time you run a version with these menus, it fills the buckets from the logs still on disk; anything Claude Code already pruned shows up as "older, no detail".
- It remembers exactly how far into each log file it has already counted, so re-checking every 15 seconds only adds *new* tokens, never double-counts, and the total keeps climbing correctly even after Claude Code deletes old logs (it prunes anything older than ~30 days).

**A note on "Sessions" tab accuracy:** Claude Code doesn't expose which exact log file belongs to which open terminal, so this is a best-effort match based on which directory each terminal is running in and which log file in that directory was written to most recently. If you have two terminals open in the exact same folder at once, they may get matched to the wrong one of each other -- everything else is unaffected.

## Version and credits

Current version: **3.13.0**, following [Semantic Versioning](https://semver.org) (MAJOR.MINOR.PATCH). The version lives in `Sources/TrackerCore/Version.swift` and is shown in Settings.

- Original app by Brody Kretz ([BrodyKretz](https://github.com/BrodyKretz/claude-token-counter))
- Redesign, new features and the Swift rewrite by Raymond Tian ([raymondtian30](https://github.com/raymondtian30/claude-tracker))

**Settings → About → Credits** shows the original creator in a section of their own, then everyone else who has commits on GitHub, with their GitHub usernames. The list is built into the app, so it works offline and the app never asks GitHub for it. To refresh it before a release, run `scripts/update-credits.sh` (needs the GitHub CLI, `gh`). It rewrites `Sources/TrackerCore/Credits.swift`.

## Project layout

```
Sources/TrackerCore/         the app's logic, plain Swift with no AppKit, so it can be tested
  TokenMath.swift            reads Claude Code's jsonl logs and does the token accounting
  UsageStats.swift           per-day buckets and the breakdown / model / project / history views
  Day.swift                  calendar days, the keys of those buckets
  CodexSource.swift          reads Codex usage from its session logs
  OpencodeSource.swift       reads opencode usage from its database (read-only)
  GeminiSource.swift         reads Gemini CLI usage from its saved chat sessions
  Tools.swift                the supported tools, detection, scanning, per-tool and combined views
  Providers.swift            OpenAI / DeepSeek / Kimi: which models are theirs, provider views
  Accounts.swift             optional provider API keys (Keychain) and account usage/balance fetching
  ToolIconSource.swift       where each tool's or provider's icon is found on this Mac
  PanelModel*.swift          what each panel tab shows, as plain data
  PanelItems.swift           the kinds of thing a panel tab can hold (tiles, bars, rows, buttons...)
  PanelLayout.swift          the panel's sizes and the arithmetic behind them
  PanelSpeeds.swift          the panel's animation speeds
  AppState*.swift            settings added to state.json on launch, changes to it, and the menu bar's text
  AppAction.swift            turns a click in the panel or Settings into what the app should do
  OpenRows.swift             which expandable panel rows are open
  Subprocess+Detached.swift  starts the restart command after an update, detached from the app
  Pricing.swift              API price table and the estimated-cost math
  Limits.swift               plan limits, when to send a usage alert, which limit is hit, and the (unavailable) free-resets value
  ClaudeUsage.swift          Claude Code's limit percentages, from Anthropic
  Notifications.swift        when and what to notify, and what to do if macOS won't show it
  Version.swift              app name, version number and credits
  Credits.swift              who made the app, for Settings > About > Credits (generated by scripts/update-credits.sh)
  Updater.swift              Check for Updates: lists newer GitHub releases, installs the newest if you say so
  ActiveSessions.swift       the Live tab's session value, chat titles, project folders (and the older process-matching helpers)
  ProcessTable.swift         the process list: one `ps`, one `ps -p` for command lines and one `lsof` per scan
  ClaudeRecords.swift        Claude Code's own record of each process (`~/.claude/sessions/<pid>.json`)
  SessionRules.swift         which processes are sessions: counted only on positive evidence, helpers merged, stale records ignored
  SessionRegistry.swift      runs scans one at a time and keeps the latest snapshot (count, rows and Stop all targets come from it)
  SessionEnrichment.swift    tokens, titles, logs and plugin tags for each session, read incrementally
  Subagents.swift            the subagents a Claude Code session is running
  SessionDiagnostics.swift   the text of Settings > Scanning > Session diagnostics
  LiveSnapshot.swift         what the Live tab shows, cut from the registry's snapshot for the current view
  ModelTiers.swift           the model tier table and the models card's sort order
  SessionControl.swift       Stop, Resume and Quit (with the force-quit fallback) for a Claude Code process, with the checks before any signal
  MonthGrid.swift            the month calendars and the From/To rules of the Custom range page
  Plugins.swift              enabled Claude Code plugins and what each did in open sessions
  Leaderboard.swift          Leaderboard (Beta) -- local friends-list storage and sorting
  GistSync.swift             Leaderboard (Beta) -- Keychain token storage + GitHub Gist API calls
  LoginItem.swift            start at login, through the LaunchAgent
  InstanceLock.swift         the lock file that keeps one copy running
  JSON.swift                 reading and writing state.json's JSON, keeping keys it doesn't know
Sources/ClaudeTracker/       the menu bar app itself (AppKit and SwiftUI)
  main.swift                 starts the app
  Panel/                     draws the panel, the Settings window and the session diagnostics window (tabs, cards, bars, chart, controls, dialogs)
  TextMeasure.swift          real text widths, for knowing when a label is cut off
  Notifier.swift             macOS notifications (UNUserNotificationCenter)
  ToolIcons.swift            loads bundled provider logos and local tool icons for the menu bar
  SingleInstance.swift       keeps one copy running; opening it again shows the running copy's panel
  AppController*.swift       ties it together: scanning, the menu bar, the panel, Settings, dialogs, updates, alerts
Tests/TrackerCoreTests/      tests for the logic in the files above
Resources/AppIcon.icns       the app's icon
build.sh                     compiles the app and builds "Claude Tracker.app" (Info.plist, icon, signature) for Applications
build_app.py                 runs build.sh for updates from 2.5.0 (the Python version); removed in a later release
install.sh / uninstall.sh    build the app and set up start-at-login / remove both
test.sh                      runs the tests
scripts/update-credits.sh    refreshes the Credits list from GitHub (run before a release)
```

## Requirements

- macOS 13 or newer
- Xcode's Command Line Tools, for Swift 5.9 or newer (`xcode-select --install`)

## Running the tests

```bash
./test.sh
```

The tests need Swift 6 (current Command Line Tools). One test compiles the whole app into a temporary folder, so it only runs when asked:

```bash
CT_SLOW_TESTS=1 ./test.sh
```

## License

MIT -- see [LICENSE](LICENSE). Copyright (c) 2026 Brody Kretz, the original creator, and (c) 2026 Raymond Tian for the work since the fork. If you copy or build on this code, keep the LICENSE file (with both copyright lines) with it; that's the MIT license's one condition.
