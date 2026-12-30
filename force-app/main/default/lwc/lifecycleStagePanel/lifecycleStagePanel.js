import { LightningElement, api } from "lwc";
import noFields from "@salesforce/label/c.LifecycleNoFields";

/** Mostra os campos de um stage. */
export default class LifecycleStagePanel extends LightningElement {
  @api recordId;
  @api objectApiName;
  /** Stage devolvido por LifecycleController, só com os campos que o usuário pode ler. */
  @api stage;

  labels = { noFields };

  get hasFields() {
    return this.stage.fields.length > 0;
  }
}
