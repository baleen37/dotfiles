// Cmd+Shift+N (keys.json: mod.open:new-worktree): opens Herdr's own New worktree
// dialog for the focused space, as its space menu does, then closes itself.
// mod.open can't pass props (herdr-app#164), so this 1x1 popup does it.
import { View, div } from "gpui-kit";
import { props, focused, openOverlay, closeOverlay, checking } from "herdr";

export default class NewWorktree extends View {
  init(_props, cx) {
    const f = focused();
    cx.timer.after(0, () => {
      closeOverlay(props()?.overlay);
      if (!checking())
        openOverlay({
          mod: "worktree",
          kind: "dialog",
          width: 440,
          height: 260,
          props: { space: f?.space, folder: f?.cwd, action: "new" },
        });
    });
  }

  render() {
    return div();
  }
}
