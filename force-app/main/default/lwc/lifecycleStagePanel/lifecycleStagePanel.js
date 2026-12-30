import { LightningElement, api } from "lwc";
import { ShowToastEvent } from "lightning/platformShowToastEvent";
import fieldRequired from "@salesforce/label/c.LifecycleFieldRequired";
import noFields from "@salesforce/label/c.LifecycleNoFields";
import pendingTitle from "@salesforce/label/c.LifecyclePendingTitle";
import save from "@salesforce/label/c.LifecycleSave";
import saved from "@salesforce/label/c.LifecycleSaved";

/**
 * Mostra as pendências e os campos de um stage. Dispara o evento "saved" depois de gravar o registro.
 */
export default class LifecycleStagePanel extends LightningElement {
  @api recordId;
  @api objectApiName;
  /** Stage devolvido por LifecycleController, só com os campos que o usuário pode ler. */
  @api stage;
  /** Pendências do stage atual; vazio nos demais. */
  @api pending;
  @api isEditable = false;

  labels = { fieldRequired, noFields, pendingTitle, save };
  isSaving = false;

  get noFieldsToShow() {
    return this.stage.fields.length === 0;
  }

  get hasPending() {
    return this.pending?.total > 0;
  }

  handleSubmit() {
    this.isSaving = true;
  }

  handleSuccess() {
    this.isSaving = false;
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
