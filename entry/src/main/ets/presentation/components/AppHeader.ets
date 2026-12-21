@Component
export struct AppHeader {
  title: ResourceStr = $r('app.string.app_name');
  showBack: boolean = false;
  showAction: boolean = false;
  actionLabel: ResourceStr = '';
  onBack: () => void = () => {};
  onAction: () => void = () => {};

  build() {
    Row() {
      if (this.showBack) {
        Button($r('app.string.back'))
          .type(ButtonType.Normal)
          .fontSize(14)
          .fontColor($r('app.color.text_secondary'))
          .backgroundColor(Color.Transparent)
          .height(44)
          .padding({ left: 0, right: 12 })
          .onClick(this.onBack)
      } else {
        Blank()
          .width(48)
      }

      Text(this.title)
        .fontSize(20)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))
        .textAlign(TextAlign.Center)
        .layoutWeight(1)

      if (this.showAction) {
        Button(this.actionLabel)
          .type(ButtonType.Normal)
          .fontSize(14)
          .fontColor($r('app.color.primary'))
          .backgroundColor(Color.Transparent)
          .height(44)
          .padding({ left: 12, right: 0 })
          .onClick(this.onAction)
      } else {
        Blank()
          .width(48)
      }
    }
    .width('100%')
    .height(56)
    .padding({ left: 20, right: 20 })
    .backgroundColor($r('app.color.page_background'))
  }
}
