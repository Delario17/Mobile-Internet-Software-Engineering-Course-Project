import { AppHeader } from '../components/AppHeader';

@Component
export struct ProjectStoragePage {
  onBack: () => void = () => {};

  @Builder
  StorageCard(title: ResourceStr, body: ResourceStr) {
    Column({ space: 8 }) {
      Text(title)
        .fontSize(17)
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.text_primary'))
        .width('100%')
      Text(body)
        .fontSize(14)
        .fontColor($r('app.color.text_secondary'))
        .lineHeight(22)
        .width('100%')
    }
    .width('100%')
    .padding(17)
    .backgroundColor($r('app.color.surface'))
    .border({ width: 1, color: $r('app.color.divider') })
    .borderRadius(15)
  }

  build() {
    Column() {
      AppHeader({
        title: $r('app.string.storage_title'),
        showBack: true,
        onBack: this.onBack
      })

      Column({ space: 12 }) {
        this.StorageCard($r('app.string.storage_local_title'), $r('app.string.storage_local_body'))
        this.StorageCard($r('app.string.storage_source_title'), $r('app.string.storage_source_body'))
      }
      .layoutWeight(1)
      .width('100%')
      .padding({ left: 20, right: 20, bottom: 24 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page_background'))
  }
}
