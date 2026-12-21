import { AppHeader } from '../components/AppHeader';

@Component
export struct SourceImportPage {
  onBack: () => void = () => {};
  onChooseFile: () => void = () => {};

  build() {
    Column() {
      AppHeader({
        title: $r('app.string.source_import_title'),
        showBack: true,
        onBack: this.onBack
      })

      Column({ space: 18 }) {
        Column({ space: 10 }) {
          Text($r('app.string.choose_audio_title'))
            .fontSize(22)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
            .width('100%')
          Text($r('app.string.choose_audio_desc'))
            .fontSize(14)
            .fontColor($r('app.color.text_secondary'))
            .lineHeight(22)
            .width('100%')
          Text($r('app.string.source_protected'))
            .fontSize(13)
            .fontColor($r('app.color.primary_text'))
            .lineHeight(20)
            .width('100%')
            .padding(12)
            .backgroundColor($r('app.color.primary_soft'))
            .borderRadius(10)
        }
        .width('100%')
        .padding(18)
        .backgroundColor($r('app.color.surface'))
        .border({ width: 1, color: $r('app.color.divider') })
        .borderRadius(16)

        Column({ space: 10 }) {
          Text($r('app.string.validation_pending'))
            .fontSize(14)
            .fontColor($r('app.color.text_secondary'))
          Button($r('app.string.choose_audio_button'))
            .type(ButtonType.Capsule)
            .fontColor($r('app.color.white'))
            .backgroundColor($r('app.color.primary'))
            .height($r('app.float.button_height'))
            .width('100%')
            .onClick(this.onChooseFile)
        }
        .width('100%')
      }
      .width('100%')
      .layoutWeight(1)
      .padding({ left: 20, right: 20, bottom: 28 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page_background'))
  }
}
