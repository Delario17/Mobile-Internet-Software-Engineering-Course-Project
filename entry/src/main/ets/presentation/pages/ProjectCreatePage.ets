import { ProjectInputMode } from '../../domain/model/ProjectModels';
import { AppHeader } from '../components/AppHeader';

@Component
export struct ProjectCreatePage {
  @Prop projectName: string = '';
  @Prop outlineText: string = '';
  @Prop selectedInputMode: ProjectInputMode = 'CAPTURE';
  @Prop busy: boolean = false;
  onBack: () => void = () => {};
  onSelectCapture: () => void = () => {};
  onSelectImport: () => void = () => {};
  onContinue: () => void = () => {};
  onProjectNameChange: (value: string) => void = () => {};
  onOutlineChange: (value: string) => void = () => {};

  build() {
    Column() {
      AppHeader({
        title: $r('app.string.create_project_title'),
        showBack: true,
        onBack: this.onBack
      })

      Scroll() {
        Column({ space: 16 }) {
          Column({ space: 8 }) {
            Text($r('app.string.project_name_label'))
              .fontSize(17)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_primary'))
              .width('100%')
            TextInput({
              text: this.projectName
            })
              .height(48)
              .fontSize(16)
              .backgroundColor($r('app.color.surface'))
              .border({ width: 1, color: $r('app.color.divider') })
              .borderRadius(12)
              .onChange(this.onProjectNameChange)
          }
          .width('100%')

          Column({ space: 8 }) {
            Row() {
              Text($r('app.string.record_whole_title'))
                .fontSize(19)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.text_primary'))
                .layoutWeight(1)
              if (this.selectedInputMode === 'CAPTURE') {
                Text($r('app.string.input_mode_selected'))
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.primary_text'))
              }
            }
            .width('100%')
          }
          .width('100%')
          .padding(18)
          .backgroundColor(this.selectedInputMode === 'CAPTURE' ?
            $r('app.color.primary_soft') : $r('app.color.surface'))
          .border({
            width: this.selectedInputMode === 'CAPTURE' ? 2 : 1,
            color: this.selectedInputMode === 'CAPTURE' ?
              $r('app.color.primary') : $r('app.color.divider')
          })
          .borderRadius(16)
          .onClick(this.onSelectCapture)

          Column({ space: 8 }) {
            Row() {
              Text($r('app.string.import_audio_title'))
                .fontSize(19)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.text_primary'))
                .layoutWeight(1)
              if (this.selectedInputMode === 'IMPORT') {
                Text($r('app.string.input_mode_selected'))
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('app.color.primary_text'))
              }
            }
            .width('100%')
          }
          .width('100%')
          .padding(18)
          .backgroundColor(this.selectedInputMode === 'IMPORT' ?
            $r('app.color.primary_soft') : $r('app.color.surface'))
          .border({
            width: this.selectedInputMode === 'IMPORT' ? 2 : 1,
            color: this.selectedInputMode === 'IMPORT' ?
              $r('app.color.primary') : $r('app.color.divider')
          })
          .borderRadius(16)
          .onClick(this.onSelectImport)

          Column({ space: 12 }) {
            Text($r('app.string.optional_inputs_title'))
              .fontSize(17)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_primary'))
              .width('100%')
            TextArea({
              text: this.outlineText
            })
              .height(92)
              .fontSize(14)
              .backgroundColor($r('app.color.page_background'))
              .borderRadius(12)
              .onChange(this.onOutlineChange)
          }
          .width('100%')
          .padding(18)
          .backgroundColor($r('app.color.surface'))
          .border({ width: 1, color: $r('app.color.divider') })
          .borderRadius(16)
        }
        .width('100%')
        .padding({ left: 20, right: 20, bottom: 20 })
      }
      .layoutWeight(1)
      .width('100%')

      Column() {
        Button(this.busy ? $r('app.string.creating_project') :
          (this.selectedInputMode === 'CAPTURE' ?
            $r('app.string.start_recording') : $r('app.string.choose_audio_button')))
          .type(ButtonType.Capsule)
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.white'))
          .backgroundColor($r('app.color.primary'))
          .enabled(!this.busy)
          .width('100%')
          .height($r('app.float.button_height'))
          .onClick(this.onContinue)
      }
      .width('100%')
      .padding({ left: 20, right: 20, bottom: 20 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page_background'))
  }
}
