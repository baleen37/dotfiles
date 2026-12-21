// Cmd+Shift+N (keys.json: mod.open:new-worktree): a New worktree dialog that puts
// the checkout where `wt switch -c` and Claude Code do, <repo>/.worktrees/<branch>,
// by running the same setup-worktree.sh. The shipped `worktree` dialog only
// knows one folder for every repo (worktrees.directory).
//
// mod.open can't pass props (herdr-app#164), so the key opens this mod empty; it
// reopens itself as a dialog with the focused space and closes the empty copy.
import { View, div } from "gpui-kit";
import { v_flex, h_flex, InputState, Input } from "gpui-base";
import {
  props,
  focused,
  spaces,
  panes,
  openOverlay,
  closeOverlay,
  exec,
  run,
  theme,
  checking,
} from "herdr";

// Replaced by Nix with the herdr-new-worktree wrapper: <branch> <folder> -> path.
const NEW_WORKTREE = "@newWorktree@";

// The focused terminal's folder, else the space's first terminal's, else where it was made.
function folderOf(f) {
  if (f?.cwd) return f.cwd;
  const s = spaces().find((x) => x.id === f?.space);
  if (!s) return null;
  const tabs = new Set((s.tabs ?? []).map((t) => t.id));
  return panes().find((p) => tabs.has(p.tab) && p.cwd)?.cwd || s.folder || null;
}

export default class NewWorktree extends View {
  init(_props, cx) {
    const p = props() ?? {};
    if (!("folder" in p)) {
      const f = focused();
      const machine = spaces().find((s) => s.id === f?.space)?.machine ?? null;
      cx.timer.after(0, () => {
        closeOverlay(p.overlay);
        if (!checking())
          openOverlay({
            mod: "new-worktree",
            kind: "dialog",
            width: 440,
            height: 200,
            props: { folder: folderOf(f), machine },
          });
      });
      this.launcher = true;
      return;
    }
    this.busy = false;
    this.error = p.machine
      ? "New worktree here works on this computer only."
      : p.folder
        ? ""
        : "No folder to start from.";
    this.input = InputState.new({ value: "", placeholder: "branch name" });
    this.input.on("change", (_e, cx) => {
      this.error = "";
      cx.notify();
    });
    this.input.on("submit", (_e, cx) => this.go(cx));
    this.handle = cx.focus_handle();
    this.handle.focus();
    cx.timer.after(50, () => this.input.focus());
  }

  close() {
    closeOverlay(props()?.overlay);
  }

  go(cx) {
    const { folder, machine } = props() ?? {};
    const branch = this.input.value().trim();
    if (this.busy || machine || !folder) return;
    if (!branch) {
      this.error = "Type a branch name.";
      return cx.notify();
    }
    this.busy = true;
    this.error = "";
    cx.notify();
    cx.spawn(async (cx) => {
      try {
        const r = await exec(NEW_WORKTREE, [branch, folder], {
          cwd: folder,
          timeout: 600_000,
        });
        const path = r.stdout.trim().split("\n").at(-1);
        if (r.code !== 0 || !path)
          throw new Error(r.stderr.trim() || "Creating the worktree failed.");
        this.close();
        // Unnamed, so the space follows the checkout folder and nests under the repo.
        run("space.new", { folder: path });
      } catch (e) {
        this.error = String(e?.message ?? e);
      }
      this.busy = false;
      cx.notify();
    });
  }

  render() {
    if (this.launcher) return div();
    const t = theme();
    const folder = props()?.folder;
    return v_flex()
      .id("new-worktree")
      .track_focus(this.handle)
      .on_key_down((e) => {
        if (e.key === "escape") this.close();
      })
      .size_full()
      .p(16)
      .gap(10)
      .bg(t.popover)
      .text_size(13)
      .child(
        div().font_semibold().text_color(t.foreground).child("New worktree"),
      )
      .child(
        div()
          .text_color(t.muted)
          .child(
            `In <repo>/.worktrees/ of ${folder ?? "?"}, branched from main (or master).`,
          ),
      )
      .child(
        Input.new(this.input)
          .h(32)
          .px(10)
          .items_center()
          .rounded(6)
          .border(1)
          .border_color(t.input)
          .bg(t.background)
          .text_color(t.foreground),
      )
      .when(Boolean(this.error), (el) =>
        el.child(div().text_color(t.blocked).child(this.error)),
      )
      .child(div().flex_1())
      .child(
        h_flex()
          .justify_end()
          .text_size(11)
          .text_color(t.dim)
          .gap(6)
          .when(this.busy, (el) =>
            el.child(
              div().frames(
                ["⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏"],
                90,
              ),
            ),
          )
          .child(this.busy ? "working…" : "↵ create · esc cancel"),
      );
  }
}
