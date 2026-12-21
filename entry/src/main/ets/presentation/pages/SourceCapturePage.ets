import { AppHeader } from '../components/AppHeader';
import { CaptureUiPhase } from '../state/AudioPatchUiState';

@Component
export struct SourceCapturePage {
  @Prop phase: CaptureUiPhase = CaptureUiPhase.IDLE;
  @Prop countdownValue: number = 0;
  @Prop durationText: string = '00:00.0';
  @Prop outlineText: string = '';
  onBack: () => void = () => {};
  onStart: () => void = () => {};
  onPause: () => void = () => {};
  onResume: () => void = () => {};
  onFinish: () => void = () => {};

  build() {
    Column() {
      AppHeader({
        title: $r('app.string.source_capture_title'),
        showBack: true,
        onBack: this.onBack
      })

      Scroll() {
        Column({ space: 18 }) {
          Column({ space: 8 }) {
            Text($r('app.string.capture_ready'))
              .fontSize(21)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.text_primary'))
            Text($r('app.string.capture_ready_desc'))
              .fontSize(14)
              .fontColor($r('app.color.text_secondary'))
              .lineHeight(22)
              .textAlign(TextAlign.Center)
          }
          .width('100%')

          Column({ space: 8 }) {
            if (this.phase === CaptureUiPhase.COUNTDOWN) {
              Text($r('app.string.capture_countdown_title'))
                .fontSize(13)
                .fontColor($r('app.color.text_tertiary'))
              Text(this.countdownValue.toString())
                .fontSize(64)
                .fontWeight(FontWeight.Bold)
                .fontColor($r('app.color.primary'))
            } else {
              Text($r('app.string.recording_time'))
                .fontSize(13)
                .fontColor($r('app.color.text_tertiary'))
              Text(this.durationText)
                .fontSize(48)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.text_primary'))
            }
          }
          .width('100%')
          .padding({ top: 28, bottom: 28 })
          .backgroundColor($r('app.color.surface'))
          .borderRadius(18)
          .border({ width: 1, color: $r('app.color.divider') })

          if (this.outlineText.length > 0) {
            Column({ space: 8 }) {
              Text($r('app.string.outline_reference'))
                .fontSize(13)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.text_secondary'))
                .width('100%')
              Text(this.outlineText)
                .fontSize(15)
                .fontColor($r('app.color.text_primary'))
                .lineHeight(24)
                .width('100%')
            }
            .width('100%')
            .padding(16)
            .backgroundColor($r('app.color.surface'))
            .borderRadius(15)
          }
        }
        .width('100%')
        .padding({ left: 20, right: 20, bottom: 24 })
      }
      .layoutWeight(1)
      .width('100%')

      Column({ space: 10 }) {
        if (this.phase === CaptureUiPhase.IDLE) {
          Button($r('app.string.start_recording'))
            .type(ButtonType.Capsule)
            .fontColor($r('app.color.white'))
            .backgroundColor($r('app.color.primary'))
            .width('100%')
            .height($r('app.float.button_height'))
            .onClick(this.onStart)
        } else if (this.phase === CaptureUiPhase.COUNTDOWN) {
          Button($r('app.string.capture_countdown_button', this.countdownValue))
            .type(ButtonType.Capsule)
            .fontColor($r('app.color.primary'))
            .backgroundColor($r('app.color.primary_soft'))
            .enabled(false)
            .width('100%')
            .height($r('app.float.button_height'))
        } else if (this.phase === CaptureUiPhase.STARTING) {
          Button($r('app.string.starting_recording'))
            .type(ButtonType.Capsule)
            .fontColor($r('app.color.text_secondary'))
            .backgroundColor($r('app.color.surface_muted'))
            .enabled(false)
            .width('100%')
            .height($r('app.float.button_height'))
        } else if (this.phase === CaptureUiPhase.RECORDING) {
          Button($r('app.string.pause_recording'))
            .type(ButtonType.Capsule)
            .fontColor($r('app.color.primary'))
            .backgroundColor($r('app.color.primary_soft'))
            .width('100%')
            .height(48)
            .onClick(this.onPause)
          Button($r('app.string.finish_recording'))
            .type(ButtonType.Capsule)
            .fontColor($r('app.color.white'))
            .backgroundColor($r('app.color.primary'))
            .width('100%')
            .height($r('app.float.button_height'))
            .onClick(this.onFinish)
        } else {
          Button($r('app.string.resume_recording'))
            .type(ButtonType.Capsule)
            .fontColor($r('app.color.white'))
            .backgroundColor($r('app.color.primary'))
            .width('100%')
            .height($r('app.float.button_height'))
            .onClick(this.onResume)
          Button($r('app.string.finish_recording'))
            .type(ButtonType.Capsule)
            .fontColor($r('app.color.primary'))
            .backgroundColor($r('app.color.primary_soft'))
            .width('100%')
            .height(48)
            .onClick(this.onFinish)
        }
      }
      .width('100%')
      .padding({ left: 20, right: 20, top: 12, bottom: 20 })
      .backgroundColor($r('app.color.page_background'))
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page_background'))
  }
}
