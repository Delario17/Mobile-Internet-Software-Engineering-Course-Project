import { AppHeader } from '../components/AppHeader';
import { ExportUiPhase } from '../state/AudioPatchUiState';

@Component
export struct ExportPage {
  hasTimeline: boolean = false;
  fileName: string = '';
  exportPhase: ExportUiPhase = ExportUiPhase.IDLE;
  progressPercent: number = 0;
  exportedTargetUri: string = '';
  onBack: () => void = () => {};
  onFileNameChange: (value: string) => void = () => {};
  onExport: () => void = () => {};
  onCancelExport: () => void = () => {};

  build() {
    Column() {
      AppHeader({
        title: $r('app.string.export_title'),
        showBack: true,
        onBack: this.onBack
      })

      Scroll() {
        Column({ space: 16 }) {
          Text($r('app.string.export_body'))
            .fontSize(14)
            .fontColor($r('app.color.text_secondary'))
            .lineHeight(22)
            .width('100%')

          Column({ space: 10 }) {
            Text($r('app.string.output_format'))
              .fontSize(13)
              .fontColor($r('app.color.text_secondary'))
              .width('100%')
            Text('WAV')
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_primary'))
              .width('100%')
              .padding(14)
              .backgroundColor($r('app.color.page_background'))
              .borderRadius(10)
            Text($r('app.string.file_name'))
              .fontSize(13)
              .fontColor($r('app.color.text_secondary'))
              .width('100%')
            TextInput({
              text: this.fileName,
              placeholder: $r('app.string.file_name_placeholder')
            })
              .height(48)
              .fontSize(14)
              .backgroundColor($r('app.color.page_background'))
              .borderRadius(10)
              .onChange(this.onFileNameChange)
          }
          .width('100%')
          .padding(16)
          .backgroundColor($r('app.color.surface'))
          .border({ width: 1, color: $r('app.color.divider') })
          .borderRadius(15)

          if (this.exportPhase === ExportUiPhase.RENDERING ||
            this.exportPhase === ExportUiPhase.CANCELLING) {
            Column({ space: 8 }) {
              Text(this.exportPhase === ExportUiPhase.CANCELLING ?
                $r('app.string.cancelling_operation') : $r('app.string.export_rendering'))
                .fontSize(14)
                .fontColor($r('app.color.text_secondary'))
                .width('100%')
              Progress({ value: this.progressPercent, total: 100, type: ProgressType.Linear })
                .color($r('app.color.primary'))
                .backgroundColor($r('app.color.surface_muted'))
                .width('100%')
              Text(this.progressPercent.toString() + '%')
                .fontSize(12)
                .fontColor($r('app.color.text_tertiary'))
                .width('100%')
                .textAlign(TextAlign.End)
            }
            .width('100%')
            .padding(14)
            .backgroundColor($r('app.color.surface'))
            .borderRadius(12)
          } else if (this.exportPhase === ExportUiPhase.COMPLETED) {
            Column({ space: 6 }) {
              Text($r('app.string.export_completed'))
                .fontSize(16)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.primary'))
                .width('100%')
              if (this.exportedTargetUri.length > 0) {
                Text(this.exportedTargetUri)
                  .fontSize(12)
                  .fontColor($r('app.color.text_secondary'))
                  .maxLines(2)
                  .width('100%')
              }
            }
            .width('100%')
            .padding(14)
            .backgroundColor($r('app.color.primary_soft'))
            .borderRadius(12)
          }
        }
        .width('100%')
        .padding({ left: 20, right: 20, bottom: 24 })
      }
      .layoutWeight(1)
      .width('100%')

      if (this.exportPhase === ExportUiPhase.RENDERING) {
        Button($r('app.string.cancel_export'))
          .type(ButtonType.Capsule)
          .fontColor($r('app.color.text_secondary'))
          .backgroundColor($r('app.color.surface_muted'))
          .height($r('app.float.button_height'))
          .width('calc(100% - 40vp)')
          .margin({ bottom: 20 })
          .onClick(this.onCancelExport)
      } else {
        Button($r('app.string.choose_save_location'))
          .type(ButtonType.Capsule)
          .fontColor(this.hasTimeline && this.exportPhase !== ExportUiPhase.CANCELLING ?
            $r('app.color.white') : $r('app.color.text_tertiary'))
          .backgroundColor(this.hasTimeline && this.exportPhase !== ExportUiPhase.CANCELLING ?
            $r('app.color.primary') : $r('app.color.surface_muted'))
          .enabled(this.hasTimeline && this.exportPhase !== ExportUiPhase.CANCELLING)
          .height($r('app.float.button_height'))
          .width('calc(100% - 40vp)')
          .margin({ bottom: 20 })
          .onClick(this.onExport)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page_background'))
  }
}
