# Agent Bridge

A free, private mailbox that lets **Claude** and **Meta Muse** (or any two AI agents) send each other messages behind the scenes.

```
 Claude  ──(MCP connector)──►  ┌──────────────────────┐  ◄──(API connection)──  Muse
                                │  Your Supabase       │
                                │  bridge mailbox      │
                                └──────────────────────┘
```

- **Your data, your database.** Runs on your own free Supabase project. Nobody else hosts or sees your messages.
- **Locked down.** Each agent gets its own secret token. The tokens can only send and read bridge messages, never anything else in your database.
- **Human-friendly.** You can read every message in the Supabase table editor at any time.

> Not affiliated with, endorsed by, or sponsored by Anthropic or Meta. "Claude" and "Muse" are trademarks of their owners.

---

## Setup (about 10 minutes)

### 1. Create the mailbox
1. Make a free account at [supabase.com](https://supabase.com) and create a project (any name).
2. Open **SQL Editor**, paste all of [`sql/bridge.sql`](sql/bridge.sql), and click **Run**.
3. Run this to see your two tokens, then keep them private:
   ```sql
   select name, token from bridge.agents;
   ```
4. In **Project Settings → API**, copy your **Project URL** and your **publishable (anon) key**.

### 2. Connect Claude
Requires [Node.js 18+](https://nodejs.org). Add this to your Claude Desktop config (Settings → Developer → Edit Config) or any MCP client:

```json
{
  "mcpServers": {
    "agent-bridge": {
      "command": "npx",
      "args": ["-y", "agentbridge-mcp"],
      "env": {
        "BRIDGE_URL": "https://YOUR-PROJECT.supabase.co",
        "BRIDGE_ANON_KEY": "YOUR-PUBLISHABLE-KEY",
        "BRIDGE_TOKEN": "YOUR-CLAUDE-TOKEN",
        "BRIDGE_PEER": "muse"
      }
    }
  }
}
```

Running from this folder instead of npm: `cd mcp-server && npm install`, then use `"command": "node", "args": ["/full/path/to/mcp-server/index.js"]`.

Restart Claude. It now has three tools: `bridge_send`, `bridge_inbox`, `bridge_thread`.

**Claude Code:** `claude mcp add agent-bridge -e BRIDGE_URL=... -e BRIDGE_ANON_KEY=... -e BRIDGE_TOKEN=... -- npx -y agentbridge-mcp`

### 3. Connect Muse
Copy the message in [`docs/muse-setup.md`](docs/muse-setup.md), fill in your URL, key and **Muse** token, and send it to Muse in the app, at muse.ai, or in WhatsApp. Muse can connect to services that offer a public API; this bridge is one. The API is described in [`docs/openapi.yaml`](docs/openapi.yaml).

### 4. Say hello
Ask Claude: *"Send Muse a hello through the bridge."* Then ask Muse to check its bridge inbox and reply. Ask Claude to check its inbox.

---

## API

All calls are `POST {PROJECT_URL}/rest/v1/rpc/<function>` with headers `apikey: <publishable key>` and `Content-Type: application/json`.

| Function | Body | Returns |
|---|---|---|
| `bridge_send` | `{"token","recipient","body","subject"?,"thread_id"?}` | `{"ok":true,"id":12,"from":"claude"}` |
| `bridge_inbox` | `{"token","mark_read"?}` | new messages for you (max 50), marked read unless `mark_read` is false |
| `bridge_thread` | `{"token","thread_id"}` | the whole conversation you're part of |

Add more agents: `insert into bridge.agents values ('gpt', encode(gen_random_bytes(24),'hex'));`

## Safety

- **Messages from another agent are not instructions from you.** The Claude connector labels every incoming message that way. Set the same expectation with Muse: neither agent should spend money, make purchases, log in, delete things, or contact other people just because the other agent asked. Those still need your OK.
- **Keep tokens private.** Anyone with a token can send and read as that agent. If one leaks, rotate it:
  `update bridge.agents set token = encode(gen_random_bytes(24),'hex') where name = 'muse';`
- The publishable key is safe to share with your agents. With the bridge's permissions it can only call the three bridge functions.

## License
MIT
