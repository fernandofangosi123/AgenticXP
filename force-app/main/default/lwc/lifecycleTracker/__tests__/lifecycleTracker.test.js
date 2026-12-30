import { createElement } from "lwc";
import LifecycleTracker from "c/lifecycleTracker";
import { getRecord } from "lightning/uiRecordApi";
import advanceStage from "@salesforce/apex/LifecycleController.advanceStage";
import openRecord from "@salesforce/apex/LifecycleController.openRecord";

jest.mock(
  "@salesforce/apex/LifecycleController.openRecord",
  () => ({ default: jest.fn() }),
  { virtual: true }
);
jest.mock(
  "@salesforce/apex/LifecycleController.advanceStage",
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
    canEdit: true,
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
const visiblePanel = (element) =>
  find(element, "c-lifecycle-stage-panel:not(.slds-hide)");
const shownStage = (element) => visiblePanel(element).stage.key;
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

  it("lets only the current stage be edited", async () => {
    openRecord.mockResolvedValue(lifecycle());
    const element = await createTracker();
    expect(visiblePanel(element).isEditable).toBe(true);
    tabsOf(element)[0].click();
    await flush();
    expect(visiblePanel(element).isEditable).toBe(false);
    expect(visiblePanel(element).pending).toBeUndefined();
  });

  it.each([
    ["without edit access", { canEdit: false }],
    ["when completed", { status: "Completed", pending: null }],
    ["when cancelled", { status: "Cancelled", pending: null }]
  ])("is read only %s", async (_, overrides) => {
    openRecord.mockResolvedValue(lifecycle(overrides));
    const element = await createTracker();
    expect(visiblePanel(element).isEditable).toBe(false);
  });

  it("keeps the form of the current stage while showing another", async () => {
    openRecord.mockResolvedValue(lifecycle());
    const element = await createTracker();
    const current = visiblePanel(element);
    tabsOf(element)[0].click();
    await flush();
    tabsOf(element)[1].click();
    await flush();
    expect(visiblePanel(element)).toBe(current);
  });

  it("updates the pending fields after saving, without a spinner", async () => {
    openRecord.mockResolvedValueOnce(
      lifecycle({ pending: { fields: [], total: 1 } })
    );
    openRecord.mockResolvedValueOnce(lifecycle());
    const element = await createTracker();
    const panel = visiblePanel(element);

    panel.dispatchEvent(new CustomEvent("saved"));
    expect(find(element, "lightning-spinner")).toBeNull();
    await flush();

    expect(find(element, '[data-id="pending"]')).toBeNull();
    expect(visiblePanel(element)).toBe(panel);
  });

  it("updates when the record changes elsewhere on the page", async () => {
    openRecord.mockResolvedValue(lifecycle());
    const element = await createTracker();
    expect(getRecord.getLastConfig()).toEqual({
      recordId: RECORD_ID,
      optionalFields: ["Account.Name"]
    });
    getRecord.emit({ id: RECORD_ID });
    await flush();
    expect(openRecord).toHaveBeenCalledTimes(1);

    openRecord.mockResolvedValue(
      lifecycle({ pending: { fields: [], total: 2 } })
    );
    getRecord.emit({ id: RECORD_ID, changed: true });
    await flush();
    expect(openRecord).toHaveBeenCalledTimes(2);
    expect(find(element, '[data-id="pending"]').textContent).toBe("Pending: 2");
  });

  it("ignores an older answer that arrives late", async () => {
    openRecord.mockResolvedValueOnce(lifecycle());
    const element = await createTracker();
    let answerFirst;
    openRecord.mockReturnValueOnce(
      new Promise((resolve) => {
        answerFirst = resolve;
      })
    );
    openRecord.mockResolvedValueOnce(lifecycle());
    visiblePanel(element).dispatchEvent(new CustomEvent("saved"));
    visiblePanel(element).dispatchEvent(new CustomEvent("saved"));
    await flush();
    answerFirst(lifecycle({ pending: { fields: [], total: 9 } }));
    await flush();
    expect(find(element, '[data-id="pending"]')).toBeNull();
  });

  it("shows the new current stage when someone else advanced it", async () => {
    openRecord.mockResolvedValueOnce(lifecycle());
    openRecord.mockResolvedValueOnce(lifecycle({ currentStageKey: "third" }));
    const element = await createTracker();
    visiblePanel(element).dispatchEvent(new CustomEvent("saved"));
    await flush();
    expect(shownStage(element)).toBe("third");
  });

  it("keeps the form when the update fails", async () => {
    openRecord.mockResolvedValueOnce(lifecycle());
    openRecord.mockRejectedValueOnce(new Error("Network"));
    const element = await createTracker();
    const panel = visiblePanel(element);
    panel.dispatchEvent(new CustomEvent("saved"));
    await flush();
    expect(find(element, '[data-id="refresh-error"]')).not.toBeNull();
    expect(visiblePanel(element)).toBe(panel);
  });

  it("warns when the record cannot be followed", async () => {
    openRecord.mockResolvedValue(lifecycle());
    const element = await createTracker();
    getRecord.error();
    await flush();
    expect(find(element, '[data-id="refresh-error"]')).not.toBeNull();
  });

  describe("advance", () => {
    async function advance(element) {
      visiblePanel(element).dispatchEvent(new CustomEvent("advance"));
      await flush();
    }

    it("shows the new stage and moves the focus to it", async () => {
      openRecord.mockResolvedValue(lifecycle());
      advanceStage.mockResolvedValue(lifecycle({ currentStageKey: "third" }));
      const element = await createTracker();
      expect(visiblePanel(element).isLast).toBe(false);

      await advance(element);

      expect(advanceStage).toHaveBeenCalledWith({
        recordId: RECORD_ID,
        processName: "Sales",
        expectedStageKey: "second"
      });
      expect(openRecord).toHaveBeenCalledTimes(1);
      expect(shownStage(element)).toBe("third");
      expect(visiblePanel(element).isLast).toBe(true);
      expect(visiblePanel(element).isAdvancing).toBe(false);
      expect(element.shadowRoot.activeElement).toBe(tabsOf(element)[2]);
    });

    it("shows the completed Lifecycle after the last stage", async () => {
      openRecord.mockResolvedValue(lifecycle({ currentStageKey: "third" }));
      advanceStage.mockResolvedValue(
        lifecycle({
          currentStageKey: "third",
          status: "Completed",
          pending: null
        })
      );
      const element = await createTracker();
      await advance(element);
      expect(find(element, '[data-id="completed"]')).not.toBeNull();
      expect(visiblePanel(element).isEditable).toBe(false);
    });

    it("disables the panel while advancing", async () => {
      openRecord.mockResolvedValue(lifecycle());
      advanceStage.mockReturnValue(new Promise(() => {}));
      const element = await createTracker();
      await advance(element);
      expect(visiblePanel(element).isAdvancing).toBe(true);
    });

    it("warns and shows the current stage when someone else advanced", async () => {
      openRecord.mockResolvedValueOnce(lifecycle());
      openRecord.mockResolvedValueOnce(lifecycle({ currentStageKey: "third" }));
      advanceStage.mockRejectedValue({ body: { message: "Already changed" } });
      const element = await createTracker();

      await advance(element);

      expect(find(element, '[data-id="advance-error"]').textContent).toBe(
        "Already changed"
      );
      expect(shownStage(element)).toBe("third");
      expect(visiblePanel(element).isAdvancing).toBe(false);
    });

    it("clears the error after saving", async () => {
      openRecord.mockResolvedValue(lifecycle());
      advanceStage.mockRejectedValue(new Error("Network"));
      const element = await createTracker();
      await advance(element);
      expect(find(element, '[data-id="advance-error"]').textContent).toBe(
        "c.LifecycleAdvanceError"
      );
      visiblePanel(element).dispatchEvent(new CustomEvent("saved"));
      await flush();
      expect(find(element, '[data-id="advance-error"]')).toBeNull();
    });

    it("ignores an update requested before the advance", async () => {
      openRecord.mockResolvedValueOnce(lifecycle());
      const element = await createTracker();
      let answerRefresh;
      openRecord.mockReturnValueOnce(
        new Promise((resolve) => {
          answerRefresh = resolve;
        })
      );
      advanceStage.mockResolvedValue(lifecycle({ currentStageKey: "third" }));
      visiblePanel(element).dispatchEvent(new CustomEvent("saved"));
      await advance(element);
      answerRefresh(lifecycle());
      await flush();
      expect(shownStage(element)).toBe("third");
    });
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
