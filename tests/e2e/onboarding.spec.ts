// E9a–E9e (SPEC2 §4): the gated onboarding wizard, driven through the mock's
// permission state machine. Steps are shown one at a time and unlock strictly
// on verified state.

import { expect, test } from "@playwright/test";

test("E26: Windows setup shows and saves the shortcut, then fits the readiness rows", async ({
  page,
}) => {
  await page.setViewportSize({ width: 520, height: 380 });
  await page.goto("/?platform=windows&onboarding=1&grant=microphone,capture");
  const wizard = page.getByTestId("onboarding");
  await expect(wizard).toHaveAttribute("data-step", "model");
  await page.getByTestId("pick-quickstart").click();
  await expect(wizard).toHaveAttribute("data-step", "hotkey");
  await expect(page.getByText("Settings → Hotkey", { exact: false })).toBeVisible();

  const shortcut = page.getByTestId("hotkey-chip");
  const next = page.getByTestId("onboarding-next");
  await expect(shortcut).toHaveText("Right Ctrl");
  await expect(next).toBeEnabled();
  await shortcut.click();
  await expect(next).toBeDisabled();
  await page.keyboard.press("ControlLeft+Space");
  await expect(shortcut).toHaveText("Left Ctrl + Space");
  await expect(next).toBeEnabled();
  await next.click();
  await expect(wizard).toHaveAttribute("data-step", "try");
  await expect(page.getByText("Left Ctrl + Space", { exact: true })).toBeVisible();
  for (const row of ["microphone", "hotkey", "model"]) {
    await expect(page.getByTestId(`ready-${row}`).getByText("Ready")).toBeVisible();
  }
  const readiness = page.getByTestId("readiness");
  expect(await readiness.evaluate((element) => element.scrollHeight <= element.clientHeight)).toBe(true);

  const saved = await page.evaluate(() => JSON.parse(sessionStorage.getItem("mock-settings") ?? "{}"));
  expect(saved).toMatchObject({ hotkey: "ctrl_left+space", onboarding_hotkey_confirmed: true });
  await page.getByTestId("wizard-back").click();
  await expect(wizard).toHaveAttribute("data-step", "hotkey");
  await expect(shortcut).toHaveText("Left Ctrl + Space");
});

test("E9a: microphone gate — locked until the permission is really granted", async ({
  page,
}) => {
  await page.goto("/?onboarding=1");
  const wizard = page.getByTestId("onboarding");
  await expect(wizard).toHaveAttribute("data-step", "welcome");
  await page.getByTestId("onboarding-next").click();

  await expect(wizard).toHaveAttribute("data-step", "microphone");
  // Later steps are not in the DOM — one screen at a time.
  await expect(page.getByTestId("ax-request")).not.toBeAttached();
  await expect(page.getByTestId("menubar-open")).not.toBeAttached();
  // Continue is disabled; clicking the request button alone changes nothing.
  await expect(page.getByTestId("onboarding-next")).toBeDisabled();
  await page.getByTestId("mic-request").click();
  await expect(page.getByTestId("onboarding-next")).toBeDisabled();

  // The REAL grant unlocks and auto-advances via the poll.
  await page.evaluate(() => window.__mock!.grant("microphone"));
  await expect(wizard).toHaveAttribute("data-step", "accessibility", { timeout: 5000 });
});

test("E9b: accessibility is a two-fact gate — permission alone stays locked", async ({
  page,
}) => {
  await page.goto("/?onboarding=1&grant=microphone");
  const wizard = page.getByTestId("onboarding");
  await expect(wizard).toHaveAttribute("data-step", "accessibility");

  await page.evaluate(() => window.__mock!.grant("accessibility"));
  // Permission is granted but the listener isn't armed: still locked.
  await expect(page.getByTestId("arming-note")).toBeVisible({ timeout: 5000 });
  await expect(page.getByTestId("onboarding-next")).toBeDisabled();
  await expect(wizard).toHaveAttribute("data-step", "accessibility");

  // capture-ready flips → gate met → auto-advance to menubar.
  await page.evaluate(() => window.__mock!.grant("capture"));
  await expect(wizard).toHaveAttribute("data-step", "menubar", { timeout: 5000 });
});

test("E9c: menu-bar gate — grant auto-advances; deferral records and advances", async ({
  page,
}) => {
  await page.goto("/?onboarding=1&grant=microphone,accessibility,capture");
  const wizard = page.getByTestId("onboarding");
  await expect(wizard).toHaveAttribute("data-step", "menubar");
  await expect(page.getByTestId("onboarding-next")).toBeDisabled();

  await page.evaluate(() => window.__mock!.grant("menubar"));
  await expect(wizard).toHaveAttribute("data-step", "model", { timeout: 5000 });
});

test("E9c-defer: deferring the menu-bar gate persists the deferral", async ({ page }) => {
  await page.goto("/?onboarding=1&grant=microphone,accessibility,capture");
  const wizard = page.getByTestId("onboarding");
  await expect(wizard).toHaveAttribute("data-step", "menubar");

  await page.getByTestId("menubar-defer").click();
  await expect(wizard).toHaveAttribute("data-step", "model");
  const savedSettingsJson = await page.evaluate(() => {
    const saves = window.__mock!.calls().filter((c) => c.command === "set_settings");
    return JSON.stringify(saves[saves.length - 1]?.args?.settings ?? {});
  });
  // The deferral list in the persisted settings must record the menubar gate.
  expect(savedSettingsJson).toContain('"menubar"');
});

/**
 * Advance from the model step to Try It. The model gate transitioning
 * unmet -> met can AUTO-advance the wizard (SPEC2) on a poll tick before an
 * explicit Continue click lands — a real race on slow CI runners (root-caused
 * from the run-29203871806 trace: "element was detached from the DOM").
 * Accept either path; the destination assertion is unchanged.
 */
async function continueToTry(page: import("@playwright/test").Page) {
  const wizard = page.getByTestId("onboarding");
  await expect
    .poll(
      async () => {
        const step = await wizard.getAttribute("data-step");
        if (step === "try") return "try";
        const next = page.getByTestId("onboarding-next");
        if (await next.isVisible().catch(() => false)) {
          await next.click({ timeout: 500 }).catch(() => {});
        }
        return wizard.getAttribute("data-step");
      },
      { timeout: 15000 },
    )
    .toBe("try");
}

test("E9d: model gate — Continue absent until a model is downloaded AND active", async ({
  page,
}) => {
  await page.goto("/?onboarding=1&grant=microphone,accessibility,capture,menubar");
  const wizard = page.getByTestId("onboarding");
  await expect(wizard).toHaveAttribute("data-step", "model");
  await expect(page.getByTestId("onboarding-next")).not.toBeAttached();

  await page.getByTestId("pick-quickstart").click();
  // Download simulates, activates, then the verified gate opens.
  await continueToTry(page);
  await expect(wizard).toHaveAttribute("data-step", "try");
});

test("E9e: resume opens at the first unmet gate; Finish completes exactly once", async ({
  page,
}) => {
  // Mic + accessibility + capture pre-granted -> resume lands on menubar.
  await page.goto("/?onboarding=1&grant=microphone,accessibility,capture");
  const wizard = page.getByTestId("onboarding");
  await expect(wizard).toHaveAttribute("data-step", "menubar");
  await expect(page.getByTestId("mic-request")).not.toBeAttached();

  // Finish the remaining gates.
  await page.evaluate(() => window.__mock!.grant("menubar"));
  await expect(wizard).toHaveAttribute("data-step", "model", { timeout: 5000 });
  await page.getByTestId("pick-quickstart").click();
  await continueToTry(page);

  // Try-it readiness panel is all green, then Finish.
  await expect(wizard).toHaveAttribute("data-step", "try");
  for (const row of ["microphone", "accessibility", "menubar", "model"]) {
    await expect(page.getByTestId(`ready-${row}`).getByText("Ready")).toBeVisible();
  }
  await page.getByTestId("onboarding-finish").click();

  // onboarding_complete set exactly once, and the settings UI takes over.
  await expect(page.getByTestId("settings-root")).toBeVisible();
  const completions = await page.evaluate(
    () =>
      window
        .__mock!.calls()
        .filter(
          (c) =>
            c.command === "set_settings" &&
            (c.args?.settings as { onboarding_complete?: boolean })?.onboarding_complete === true,
        ).length,
  );
  expect(completions).toBe(1);
});
