import { createElement } from "lwc";
import LifecycleStagePanel from "c/lifecycleStagePanel";

function createPanel(fields) {
  const element = createElement("c-lifecycle-stage-panel", {
    is: LifecycleStagePanel
  });
  element.recordId = "001000000000001AAA";
  element.objectApiName = "Account";
  element.stage = { key: "first", fields };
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
