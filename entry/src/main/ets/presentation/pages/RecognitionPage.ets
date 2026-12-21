import { AppHeader } from '../components/AppHeader';
import { OperationProgressView } from '../components/OperationProgressView';
import { RecognitionUiPhase } from '../state/AudioPatchUiState';

@Component
export struct RecognitionPage {
  @Prop phase: RecognitionUiPhase = RecognitionUiPhase.IDLE;
  @Prop progressPercent: number = 0;
  @Prop recoveryIssueCount: number = 0;
  @Prop errorCode: string = '';
  onBack: () => void = () => {};
  onCancel: () => void = () => {};
  onRetry: () => void = () => {};

  build() {
    Column() {
      AppHeader({
        title: $r('app.string.recognition_title'),
        showBack: true,
        onBack: this.onBack
      })

      Column({ space: 18 }) {
        Column({ space: 8 }) {
          Text($r('app.string.recognition_heading'))
            .fontSize(22)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.text_primary'))
            .width('100%')
          Text($r('app.string.recognition_body'))
            .fontSize(14)
            .fontColor($r('app.color.text_secondary'))
            .lineHeight(22)
            .width('100%')
        }
        .width('100%')

        if (this.recoveryIssueCount > 0) {
          Text($r('app.string.recovery_completed', this.recoveryIssueCount))
            .fontSize(13)
            .fontColor($r('app.color.warning'))
            .lineHeight(20)
            .width('100%')
            .padding(12)
            .backgroundColor($r('app.color.warning_soft'))
            .borderRadius(10)
        }

        OperationProgressView({
          phase: this.phase,
          progressPercent: this.progressPercent
        })

        if (this.progressPercent > 0) {
          Progress({ value: this.progressPercent, total: 100, type: ProgressType.Linear })
            .color($r('app.color.primary'))
            .backgroundColor($r('app.color.surface_muted'))
            .width('100%')
          Text(this.progressPercent.toString() + '%')
            .fontSize(12)
            .fontColor($r('app.color.text_secondary'))
            .width('100%')
            .textAlign(TextAlign.End)
        }

        if (this.phase === RecognitionUiPhase.IDLE) {
          Column({ space: 6 }) {
            Text($r('app.string.recognition_ready_title'))
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.warning'))
              .width('100%')
            Text($r('app.string.recognition_ready_body'))
              .fontSize(13)
              .fontColor($r('app.color.text_secondary'))
              .lineHeight(20)
              .width('100%')
          }
          .width('100%')
          .padding(14)
          .backgroundColor($r('app.color.warning_soft'))
          .borderRadius(12)
          Button($r('app.string.retry_recognition'))
            .type(ButtonType.Capsule)
            .fontColor($r('app.color.white'))
            .backgroundColor($r('app.color.primary'))
            .height(46)
            .width('100%')
            .onClick(this.onRetry)
        } else if (this.phase === RecognitionUiPhase.FAILED) {
          Column({ space: 6 }) {
            Text($r('app.string.recognition_failed_title'))
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.warning'))
              .width('100%')
            Text($r('app.string.recognition_failed_body', this.errorCode))
              .fontSize(13)
              .fontColor($r('app.color.text_secondary'))
              .lineHeight(20)
              .width('100%')
          }
          .width('100%')
          .padding(14)
          .backgroundColor($r('app.color.warning_soft'))
          .borderRadius(12)
          Button($r('app.string.retry_recognition'))
            .type(ButtonType.Capsule)
            .fontColor($r('app.color.white'))
            .backgroundColor($r('app.color.primary'))
            .height(46)
            .width('100%')
            .onClick(this.onRetry)
        }
      }
      .layoutWeight(1)
      .width('100%')
      .padding({ left: 20, right: 20, bottom: 20 })

      Button($r('app.string.cancel_recognition'))
        .type(ButtonType.Capsule)
        .fontColor($r('app.color.text_secondary'))
        .backgroundColor($r('app.color.surface_muted'))
        .width('calc(100% - 40vp)')
        .height(48)
        .margin({ bottom: 20 })
        .enabled(this.phase !== RecognitionUiPhase.CANCELLING)
        .onClick(this.onCancel)
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page_background'))
  }
}
