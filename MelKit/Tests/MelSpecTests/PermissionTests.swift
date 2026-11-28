import Testing
@testable import MelSpec

struct PermissionTests {
    private func bash(_ command: String) -> PermissionAsk {
        PermissionAsk(id: "t", tool: "Bash", detail: command, rule: "Bash(\(command))")
    }

    /// OQ #40: Always allow keeps a command's start per piece, so the next variant doesn't ask again.
    @Test func aCommandIsAllowedByItsStart() {
        #expect(bash("cd apps/web; mkdir -p src && pnpm test --run").rules == ["Bash(mkdir *)", "Bash(pnpm test *)"])
        #expect(bash("npm run build 2>&1 | tail -5").rules == ["Bash(npm run *)", "Bash(tail *)"])
        #expect(bash("CI=1 git -C x status").rules == ["Bash(git status *)"])
        #expect(bash("git -c a=b --no-pager -C /x log -3").rules == ["Bash(git log *)"])
        #expect(bash("cd x").rules == ["Bash(cd x)"])
        let allowed = Set(["Bash(mkdir *)", "Bash(pnpm test *)"])
        #expect(bash("cd web && pnpm test").isAllowed(by: allowed))
        #expect(bash("mkdir a || pnpm test --watch").isAllowed(by: allowed))
        #expect(!bash("pnpm test; rm -rf x").isAllowed(by: allowed))
        #expect(!bash("mkdir $(rm -rf x)").isAllowed(by: allowed))
        #expect(!bash("pnpm install").isAllowed(by: allowed))
    }

    /// Separators inside quotes and heredoc bodies aren't pieces (the 0.13 file broke on these).
    @Test func quotesAndHeredocsStayInOnePiece() {
        let command = """
        cd /a/web; python3 - <<'EOF'
        s = open('p').read(); print(s | 2)
        EOF
        cat > x.tsx <<EOF
        export const a = 1 && 2;
        EOF
        sed -i 's/a;b/c|d/' x.tsx && sh check.sh
        """
        #expect(ShellCommand.prefixes(command) == ["python3", "cat", "sed", "sh"])
        #expect(ShellCommand.pieces("echo \"a; b\" | grep 'c && d'") == ["echo \"a; b\"", "grep 'c && d'"])
    }

    /// Reads and the run's own commit go through without asking, also with `cd` and `git -C`.
    @Test func readsAndTheCommitDontAsk() {
        #expect(bash("cd /a/specs && sed -n 1,34p E.md; grep -n x A.md | head -80; cat p.md").isAllowed(by: []))
        #expect(bash("git -C /a add apps/web && git -C /a commit -q -m \"feat: x\"").isAllowed(by: []))
        #expect(bash("git status --short; git ls-files apps | head").isAllowed(by: []))
        #expect(!bash("cat > x.ts <<'EOF'\na\nEOF").isAllowed(by: []))
        #expect(!bash("grep x a > b").isAllowed(by: []))
        #expect(!bash("sed -i 's/a/b/' x").isAllowed(by: []))
        #expect(!bash("sed -n -i 1p x").isAllowed(by: []))
        #expect(!bash("git -C /a push").isAllowed(by: []))
        #expect(!bash("git commit -m \"$(cat msg)\"").isAllowed(by: []))
        #expect(!bash("python3 x.py").isAllowed(by: []))
    }

    @Test func aFileKeepsItsPath() {
        let edit = PermissionAsk(id: "t", tool: "Edit", detail: "/a/b.txt", rule: "Edit(//a/b.txt)")
        #expect(edit.rules == ["Edit(//a/b.txt)"])
        #expect(edit.isAllowed(by: ["Edit(//a/b.txt)"]))
    }
}
