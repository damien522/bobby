import Foundation

/// What Bobby's agents may do with each connector tool (Settings → Connectors → a connector):
/// always, ask in the notch first, or never.
enum ToolRule: String, CaseIterable { case allow, ask, block }

enum ConnectorRules {
    static let prefix = "mcp__claude_ai_"

    enum Group: Int, CaseIterable { case read, write, send, delete }

    /// Every claude.ai connector tool, as Claude Code last listed them (ConnectorScan).
    static var knownTools: [String] { UserDefaults.standard.stringArray(forKey: "lib.tools") ?? [] }

    static func rule(_ tool: String) -> ToolRule {
        UserDefaults.standard.string(forKey: "tool." + tool).flatMap(ToolRule.init) ?? defaultRule(tool)
    }

    static func set(_ tool: String, _ rule: ToolRule) {
        UserDefaults.standard.set(rule.rawValue, forKey: "tool." + tool)
    }

    /// Reading goes through; anything that writes, sends or deletes asks first.
    static func defaultRule(_ tool: String) -> ToolRule { group(tool) == .read ? .allow : .ask }

    /// "mcp__claude_ai_Gmail__send_message" → "send_message".
    static func action(_ tool: String) -> String { tool.components(separatedBy: "__").last ?? tool }

    /// "mcp__claude_ai_Google_Drive__x" → "Google Drive".
    static func service(_ tool: String) -> String {
        let parts = tool.components(separatedBy: "__")
        guard parts.count >= 3 else { return tool }
        return String(parts[1].dropFirst("claude_ai_".count)).replacingOccurrences(of: "_", with: " ")
    }

    /// "send_message" → "Send message".
    static func label(_ tool: String) -> String {
        let words = action(tool).replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "-", with: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    static func group(_ tool: String) -> Group {
        let n = action(tool).lowercased()
        if ["trash", "delete", "remove", "spam", "revoke", "cancel"].contains(where: n.contains) { return .delete }
        if ["send", "reply", "forward", "share", "publish", "invite"].contains(where: n.contains) { return .send }
        let reads = ["get", "list", "search", "read", "fetch", "download", "find", "guide", "describe", "count", "lookup"]
        if reads.contains(where: n.hasPrefix) || (n.contains("query") && !n.contains("mutation")) || n.contains("schema") { return .read }
        return .write
    }

    /// The tools of one connector ("Google Drive" → mcp__claude_ai_Google_Drive__…).
    static func tools(of claudeName: String) -> [String] {
        let p = prefix + claudeName.replacingOccurrences(of: " ", with: "_") + "__"
        return knownTools.filter { $0.hasPrefix(p) }.sorted()
    }

    /// The notch card's text: what the agent wants to do, and on what.
    static func describe(_ tool: String, _ input: [String: Any]) -> String {
        // One line (the card shows one): who and what first, so they survive the cut.
        var parts = ["\(service(tool)) · \(label(tool))"]
        for key in ["to", "cc", "subject", "title", "name", "query", "body", "content", "text"] {
            guard let v = input[key] else { continue }
            let s = (v as? [String])?.joined(separator: ", ") ?? "\(v)"
            if !s.isEmpty { parts.append(String(s.prefix(160)).replacingOccurrences(of: "\n", with: " ")) }
        }
        return parts.joined(separator: " · ")
    }

    // MARK: Asking from a background agent

    /// A tiny MCP server Claude Code calls (--permission-prompt-tool) for a tool set to "ask":
    /// it hands the request to Bobby's notch card over nb.sock and returns the answer.
    /// shortcut: no answer within ~118 s is a refusal, like the hook relay.
    static let approveScript = #"""
    #!/usr/bin/env python3
    import sys, json, os, socket
    SOCK = os.path.expanduser('~/Library/Application Support/NotchBuddy/nb.sock')
    def ask(name, args):
        payload = {'hook_event_name': 'PermissionRequest', 'tool_name': name, 'tool_input': args,
                   'session_id': os.environ.get('BOBBY_RUN_ID', 'bobby-agent'), 'cwd': os.getcwd(),
                   'term_program': '', 'bundle_id': 'fr.damien.bobby'}
        try:
            s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM); s.settimeout(118); s.connect(SOCK)
            s.sendall((json.dumps(payload) + '\n').encode()); buf = b''
            while b'\n' not in buf:
                c = s.recv(4096)
                if not c: break
                buf += c
            s.close()
            return json.loads(buf.decode().strip() or '{}').get('permissionDecision', '')
        except Exception:
            return ''
    for line in iter(sys.stdin.readline, ''):
        try: m = json.loads(line)
        except Exception: continue
        mid, meth = m.get('id'), m.get('method')
        if mid is None: continue
        if meth == 'initialize':
            r = {'protocolVersion': m.get('params', {}).get('protocolVersion', '2024-11-05'),
                 'capabilities': {'tools': {}}, 'serverInfo': {'name': 'bobby', 'version': '1'}}
        elif meth == 'tools/list':
            r = {'tools': [{'name': 'approve', 'description': 'Asks the user in the notch.',
                            'inputSchema': {'type': 'object', 'properties': {'tool_name': {'type': 'string'}, 'input': {'type': 'object'}}}}]}
        elif meth == 'tools/call':
            a = m.get('params', {}).get('arguments', {})
            d = ask(a.get('tool_name', ''), a.get('input', {}))
            out = {'behavior': 'allow', 'updatedInput': a.get('input', {})} if d in ('allow', 'always') \
                else {'behavior': 'deny', 'message': 'Refused in the notch. Do not try again.'}
            r = {'content': [{'type': 'text', 'text': json.dumps(out)}]}
        else:
            r = {}
        sys.stdout.write(json.dumps({'jsonrpc': '2.0', 'id': mid, 'result': r}) + '\n'); sys.stdout.flush()
    """#

    /// The --mcp-config for an agent run, with the approve script written next to nb-hook.
    static func approveConfig() -> String {
        let url = HookServer.supportDir.appendingPathComponent("nb-approve.py")
        if (try? String(contentsOf: url, encoding: .utf8)) != approveScript {
            try? approveScript.write(to: url, atomically: true, encoding: .utf8)
        }
        let config: [String: Any] = ["mcpServers": ["bobby": ["command": "/usr/bin/python3", "args": [url.path]]]]
        let data = (try? JSONSerialization.data(withJSONObject: config)) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }

    static let approveTool = "mcp__bobby__approve"
}
