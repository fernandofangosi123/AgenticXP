import { LightningElement, api } from "lwc";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import advance from "@salesforce/label/c.LifecycleAdvance";
import complete from "@salesforce/label/c.LifecycleComplete";
import discard from "@salesforce/label/c.LifecycleDiscard";
import fieldRequired from "@salesforce/label/c.LifecycleFieldRequired";
import noFields from "@salesforce/label/c.LifecycleNoFields";
import pendingReason from "@salesforce/label/c.LifecyclePendingReason";
import pendingTitle from "@salesforce/label/c.LifecyclePendingTitle";
import save from "@salesforce/label/c.LifecycleSave";
import saved from "@salesforce/label/c.LifecycleSaved";
import unsavedReason from "@salesforce/label/c.LifecycleUnsavedReason";

/**
 * Mostra as pendências e os campos de um stage. Dispara os eventos "saved", depois de gravar o
 * registro, e "advance", quando o usuário pede para avançar.
 */
export default class LifecycleStagePanel extends LightningElement {
  @api recordId;
  @api objectApiName;
  /** Stage devolvido por LifecycleController, só com os campos que o usuário pode ler. */
  @api stage;
  /** Pendências do stage atual; vazio nos demais. */
  @api pending;
  /** Permite editar os campos e avançar. */
  @api isEditable = false;
  @api isLast = false;
  @api isAdvancing = false;

  labels = { discard, fieldRequired, noFields, pendingTitle, save };
  isSaving = false;
  isDirty = false;

  get noFieldsToShow() {
    return this.stage.fields.length === 0;
  }

  get hasPending() {
    return this.pending?.total > 0;
  }

  get advanceLabel() {
    return this.isLast ? complete : advance;
  }

  /** Motivo que impede o avanço, ou nulo. */
  get blockReason() {
    if (this.isDirty) {
      return unsavedReason;
    }
    return this.hasPending && this.stage.blockOnPending ? pendingReason : null;
  }

  get isAdvanceDisabled() {
    return this.isSaving || this.isAdvancing || this.blockReason !== null;
  }

  get isSaveDisabled() {
    return this.isSaving || this.isAdvancing;
  }

  handleChange() {
    this.isDirty = true;
  }

  handleDiscard() {
    this.template
      .querySelectorAll("lightning-input-field")
      .forEach((input) => input.reset());
    this.isDirty = false;
  }

  handleAdvance() {
    this.dispatchEvent(new CustomEvent("advance"));
  }

  handleSubmit() {
    this.isSaving = true;
  }

  handleSuccess() {
    this.isSaving = false;
    this.isDirty = false;
    this.dispatchEvent(
      new ShowToastEvent({ title: saved, variant: "success" })
    );
    this.dispatchEvent(new CustomEvent("saved"));
  }

  // lightning-messages mostra o erro, e o formulário mantém o que foi digitado.
  handleError() {
    this.isSaving = false;
  }
}
