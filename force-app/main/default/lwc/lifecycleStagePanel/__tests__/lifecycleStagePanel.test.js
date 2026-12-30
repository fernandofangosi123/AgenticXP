import { createElement } from "lwc";
import LifecycleStagePanel from "c/lifecycleStagePanel";

function createPanel(fields, properties) {
  const element = createElement("c-lifecycle-stage-panel", {
    is: LifecycleStagePanel
  });
  element.recordId = "001000000000001AAA";
  element.objectApiName = "Account";
  element.stage = { key: "first", fields };
  Object.assign(element, properties);
  document.body.appendChild(element);
  return element;
}

describe("c-lifecycle-stage-panel", () => {
  afterEach(() => {
    while (document.body.firstChild) {
      document.body.removeChild(document.body.firstChild);
    }
  });

  it("shows the fields of the stage as read only", () => {
    const element = createPanel([{ apiName: "Name" }, { apiName: "Phone" }]);
    const form = element.shadowRoot.querySelector("lightning-record-view-form");
    expect(form.recordId).toBe("001000000000001AAA");
    expect(form.objectApiName).toBe("Account");
    const names = [
      ...element.shadowRoot.querySelectorAll("lightning-output-field")
    ].map((field) => field.fieldName);
    expect(names).toEqual(["Name", "Phone"]);
  });

  it("lets the user edit and marks the fields the stage requires", () => {
    const element = createPanel(
      [
        { apiName: "Name", required: true },
        { apiName: "Phone", required: false }
      ],
      { isEditable: true }
    );
    const inputs = [
      ...element.shadowRoot.querySelectorAll("lightning-input-field")
    ];
    expect(inputs.map((input) => input.fieldName)).toEqual(["Name", "Phone"]);
    // Um campo "required" impediria salvar com pendências.
    expect(inputs.some((input) => input.required)).toBe(false);
    expect(
      element.shadowRoot.querySelectorAll('[data-id="required"]')
    ).toHaveLength(1);
    expect(
      element.shadowRoot.querySelector("lightning-record-view-form")
    ).toBeNull();
  });

  it("lists the pending fields before the form", () => {
    const element = createPanel([{ apiName: "Name", required: true }], {
      isEditable: true,
      pending: {
        fields: [{ apiName: "Name", label: "Account Name" }],
        hiddenFieldWarning: "Someone else",
        total: 2
      }
    });
    const pending = element.shadowRoot.querySelector('[data-id="pending"]');
    expect(
      [...pending.querySelectorAll("li")].map((item) => item.textContent)
    ).toEqual(["Account Name", "Someone else"]);
    const form = element.shadowRoot.querySelector("lightning-record-edit-form");
    expect(
      pending.compareDocumentPosition(form) & Node.DOCUMENT_POSITION_FOLLOWING
    ).toBeTruthy();
  });

  it("shows no list without pending fields", () => {
    const element = createPanel([{ apiName: "Name" }], {
      pending: { fields: [], total: 0 }
    });
    expect(element.shadowRoot.querySelector('[data-id="pending"]')).toBeNull();
  });

  it("disables Save while saving and tells the parent when done", async () => {
    const element = createPanel([{ apiName: "Name" }], { isEditable: true });
    const onSaved = jest.fn();
    const onToast = jest.fn();
    element.addEventListener("saved", onSaved);
    element.addEventListener("lightning__showtoast", onToast);
    const form = element.shadowRoot.querySelector("lightning-record-edit-form");
    const button = element.shadowRoot.querySelector("lightning-button");

    form.dispatchEvent(new CustomEvent("submit"));
    await Promise.resolve();
    expect(button.disabled).toBe(true);

    form.dispatchEvent(new CustomEvent("success"));
    await Promise.resolve();
    expect(button.disabled).toBe(false);
    expect(onSaved).toHaveBeenCalledTimes(1);
    expect(onToast).toHaveBeenCalledTimes(1);
  });

  it("keeps the form and shows the messages when saving fails", async () => {
    const element = createPanel([{ apiName: "Name" }], { isEditable: true });
    const onSaved = jest.fn();
    element.addEventListener("saved", onSaved);
    const form = element.shadowRoot.querySelector("lightning-record-edit-form");
    const input = element.shadowRoot.querySelector("lightning-input-field");
    input.value = "Typed";

    form.dispatchEvent(new CustomEvent("submit"));
    form.dispatchEvent(new CustomEvent("error"));
    await Promise.resolve();

    expect(form.querySelector("lightning-messages")).not.toBeNull();
    expect(element.shadowRoot.querySelector("lightning-input-field")).toBe(
      input
    );
    expect(input.value).toBe("Typed");
    expect(element.shadowRoot.querySelector("lightning-button").disabled).toBe(
      false
    );
    expect(onSaved).not.toHaveBeenCalled();
  });

  it("tells when there are no fields", () => {
    const element = createPanel([]);
    expect(
      element.shadowRoot.querySelector("lightning-record-view-form")
    ).toBeNull();
    expect(
      element.shadowRoot.querySelector('[data-id="no-fields"]')
    ).not.toBeNull();
  });
});
