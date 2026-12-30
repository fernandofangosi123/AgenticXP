import { createElement } from "lwc";
import LifecycleTracker from "c/lifecycleTracker";
import openRecord from "@salesforce/apex/LifecycleController.openRecord";

jest.mock(
  "@salesforce/apex/LifecycleController.openRecord",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  "@salesforce/label/c.LifecyclePendingCount",
  () => ({ default: "Pending: {0}" }),
  { virtual: true }
);

const RECORD_ID = "001000000000001AAA";

function lifecycle(overrides) {
  return {
    recordId: RECORD_ID,
    status: "Open",
    currentStageKey: "second",
    isClosedWithoutLifecycle: false,
    pending: { fields: [], total: 0 },
    stages: [
      { key: "first", label: "First", icon: "standard:lead", fields: [] },
      { key: "second", label: "Second", fields: [{ apiName: "Name" }] },
      { key: "third", fields: [] }
    ],
    ...overrides
  };
}

// Espera todas as promises pendentes, inclusive a nova renderização.
const flush = () => new Promise(process.nextTick);

async function createTracker() {
  const element = createElement("c-lifecycle-tracker", {
    is: LifecycleTracker
  });
  element.recordId = RECORD_ID;
  element.objectApiName = "Account";
  element.processName = "Sales";
  document.body.appendChild(element);
  await flush();
  return element;
}

const find = (element, selector) => element.shadowRoot.querySelector(selector);
const tabsOf = (element) => [
  ...element.shadowRoot.querySelectorAll('[role="tab"]')
];
const shownStage = (element) =>
  find(element, "c-lifecycle-stage-panel").stage.key;
const classesOf = (element) => tabsOf(element).map((tab) => tab.className);

async function press(element, key) {
  const event = new KeyboardEvent("keydown", {
    key,
    bubbles: true,
    cancelable: true
  });
  find(element, '[aria-selected="true"]').dispatchEvent(event);
  await flush();
  return event;
}

describe("c-lifecycle-tracker", () => {
  afterEach(() => {
    while (document.body.firstChild) {
      document.body.removeChild(document.body.firstChild);
    }
    jest.clearAllMocks();
  });

  it("shows a spinner while loading", async () => {
    openRecord.mockReturnValue(new Promise(() => {}));
    const element = await createTracker();
    expect(find(element, "lightning-spinner")).not.toBeNull();
    expect(openRecord).toHaveBeenCalledWith({
      recordId: RECORD_ID,
      processName: "Sales"
    });
  });

  it("distinguishes completed, current and upcoming stages", async () => {
    openRecord.mockResolvedValue(lifecycle());
    const element = await createTracker();
    expect(classesOf(element)).toEqual([
      "stage stage_completed",
      "stage stage_current",
      "stage stage_upcoming"
    ]);
    const texts = tabsOf(element).map((tab) => tab.textContent);
    expect(texts[0]).toContain("c.LifecycleStageCompleted");
    expect(texts[1]).toContain("c.LifecycleStageCurrent");
    expect(texts[2]).toContain("c.LifecycleStageUpcoming");
    expect(
      tabsOf(element).map((tab) => tab.getAttribute("aria-current"))
    ).toEqual([null, "step", null]);
    expect(shownStage(element)).toBe("second");
  });

  it("falls back to the key and the default icon", async () => {
    openRecord.mockResolvedValue(lifecycle());
    const element = await createTracker();
    const third = tabsOf(element)[2];
    expect(third.querySelector(".stage-label").textContent).toBe("third");
    expect(third.querySelector("lightning-icon").iconName).toBe(
      "standard:stage"
    );
  });

  it("shows the number of pending fields only in the current stage", async () => {
    openRecord.mockResolvedValue(
      lifecycle({ pending: { fields: [], total: 3 } })
    );
    const element = await createTracker();
    const alerts = element.shadowRoot.querySelectorAll('[data-id="pending"]');
    expect(alerts).toHaveLength(1);
    expect(alerts[0].textContent).toBe("Pending: 3");
    expect(tabsOf(element)[1].contains(alerts[0])).toBe(true);
  });

  it("shows no alert without pending fields", async () => {
    openRecord.mockResolvedValue(lifecycle());
    const element = await createTracker();
    expect(find(element, '[data-id="pending"]')).toBeNull();
  });

  it("shows another stage on click without changing the process", async () => {
    openRecord.mockResolvedValue(lifecycle());
    const element = await createTracker();
    tabsOf(element)[0].click();
    await flush();
    expect(shownStage(element)).toBe("first");
    expect(tabsOf(element)[1].className).toBe("stage stage_current");
    expect(openRecord).toHaveBeenCalledTimes(1);
  });

  it.each([
    ["ArrowRight", 1, "third"],
    ["ArrowRight", 2, "first"],
    ["ArrowLeft", 1, "first"],
    ["ArrowLeft", 0, "third"],
    ["Home", 2, "first"],
    ["End", 0, "third"]
  ])("moves with %s from position %i to %s", async (key, start, expected) => {
    openRecord.mockResolvedValue(lifecycle());
    const element = await createTracker();
    tabsOf(element)[start].click();
    await flush();

    const event = await press(element, key);

    expect(event.defaultPrevented).toBe(true);
    expect(shownStage(element)).toBe(expected);
    const selected = find(element, '[aria-selected="true"]');
    expect(element.shadowRoot.activeElement).toBe(selected);
    expect(
      tabsOf(element).filter((tab) => tab.getAttribute("tabindex") === "0")
    ).toEqual([selected]);
  });

  it("ignores other keys", async () => {
    openRecord.mockResolvedValue(lifecycle());
    const element = await createTracker();
    const event = await press(element, "a");
    expect(event.defaultPrevented).toBe(false);
    expect(shownStage(element)).toBe("second");
  });

  it("shows a completed Lifecycle", async () => {
    openRecord.mockResolvedValue(
      lifecycle({
        status: "Completed",
        currentStageKey: "third",
        pending: null
      })
    );
    const element = await createTracker();
    expect(find(element, '[data-id="completed"]')).not.toBeNull();
    expect(new Set(classesOf(element))).toEqual(
      new Set(["stage stage_completed"])
    );
  });

  it("shows where the Lifecycle was cancelled", async () => {
    openRecord.mockResolvedValue(
      lifecycle({ status: "Cancelled", pending: null })
    );
    const element = await createTracker();
    expect(find(element, '[data-id="cancelled"]')).not.toBeNull();
    expect(classesOf(element)).toEqual([
      "stage stage_completed",
      "stage stage_cancelled",
      "stage stage_notReached"
    ]);
  });

  it("shows the warning of a different process", async () => {
    openRecord.mockResolvedValue(lifecycle({ warning: "Other process" }));
    const element = await createTracker();
    expect(find(element, '[data-id="warning"]').textContent).toBe(
      "Other process"
    );
  });

  it("shows a record closed without a Lifecycle", async () => {
    openRecord.mockResolvedValue({
      isClosedWithoutLifecycle: true,
      stages: []
    });
    const element = await createTracker();
    expect(find(element, '[data-id="closed-record"]')).not.toBeNull();
    expect(tabsOf(element)).toHaveLength(0);
  });

  it("shows a configuration error", async () => {
    openRecord.mockResolvedValue({
      configurationError: "No active version",
      stages: []
    });
    const element = await createTracker();
    expect(
      find(element, '[data-id="configuration-error"]').textContent
    ).toContain("No active version");
    expect(find(element, '[data-id="error"]')).toBeNull();
  });

  it("shows an unexpected error and loads again on request", async () => {
    openRecord.mockRejectedValueOnce({ body: { message: "Failed" } });
    openRecord.mockResolvedValueOnce(lifecycle());
    const element = await createTracker();
    const error = find(element, '[data-id="error"]');
    expect(error.textContent).toContain("Failed");
    error.querySelector("lightning-button").click();
    await flush();
    expect(find(element, '[data-id="error"]')).toBeNull();
    expect(tabsOf(element)).toHaveLength(3);
  });

  it("shows a generic message when the error has no details", async () => {
    openRecord.mockRejectedValue(new Error("Network"));
    const element = await createTracker();
    expect(find(element, '[data-id="error"]').textContent).not.toContain(
      "Network"
    );
  });
});
