import { UiNoticeKind } from '../state/AudioPatchUiState';

@Component
export struct CapabilityNotice {
  kind: UiNoticeKind = UiNoticeKind.CAPABILITY_NOT_CONNECTED;
  errorCode: string = '';
  onClose: () => void = () => {};

  build() {
    Column({ space: 10 }) {
      Text(this.kind === UiNoticeKind.OPERATION_FAILED ?
        $r('app.string.operation_failed_title') : $r('app.string.not_connected_title'))
        .fontSize(17)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.text_primary'))
        .width('100%')
      if (this.errorCode.length > 0) {
        Text(this.errorCode)
          .fontSize(12)
          .fontColor($r('app.color.text_tertiary'))
          .width('100%')
      }
      Text(this.kind === UiNoticeKind.OPERATION_FAILED ?
        $r('app.string.operation_failed_body') : $r('app.string.not_connected_body'))
        .fontSize(14)
        .fontColor($r('app.color.text_secondary'))
        .lineHeight(22)
        .width('100%')
      Button($r('app.string.close'))
        .type(ButtonType.Capsule)
        .fontColor($r('app.color.white'))
        .backgroundColor($r('app.color.primary'))
        .height(44)
        .width('100%')
        .onClick(this.onClose)
    }
    .width('calc(100% - 40vp)')
    .padding(18)
    .borderRadius(16)
    .backgroundColor($r('app.color.surface'))
    .border({ width: 1, color: $r('app.color.divider') })
    .margin({ bottom: 24 })
    .zIndex(10)
  }
}
