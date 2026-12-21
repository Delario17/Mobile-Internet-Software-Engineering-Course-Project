import { AppHeader } from '../components/AppHeader';
import { CaptureUiPhase, InsertPlacement } from '../state/AudioPatchUiState';

@Component
export struct InsertSegmentPage {
  @Prop selectedSegmentOrder: number = 0;
  @Prop selectedText: string = '';
  @Prop placement: InsertPlacement = 'AFTER';
  @Prop phase: CaptureUiPhase = CaptureUiPhase.IDLE;
  @Prop countdownValue: number = 0;
  @Prop durationText: string = '00:00.0';
  onBack: () => void = () => {};
  onPlacementChange: (value: InsertPlacement) => void = () => {};
  onStart: () => void = () => {};
  onStop: () => void = () => {};
  onCancel: () => void = () => {};

  build() {
    Column() {
      AppHeader({
        title: $r('app.string.insert_segment_title'),
        showBack: true,
        onBack: this.onBack
      })

      Scroll() {
        Column({ space: 16 }) {
          Column({ space: 8 }) {
            Text($r('app.string.insert_anchor', this.selectedSegmentOrder))
              .fontSize(13)
              .fontColor($r('app.color.primary_text'))
              .width('100%')
            Text(this.selectedText)
              .fontSize(18)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.text_primary'))
              .lineHeight(28)
              .width('100%')
          }
          .width('100%')
          .padding(16)
          .backgroundColor($r('app.color.surface'))
          .borderRadius(16)
          .border({ width: 1, color: $r('app.color.divider') })

          Text($r('app.string.insert_position'))
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
            .width('100%')
          Row({ space: 10 }) {
            Button($r('app.string.insert_before'))
              .type(ButtonType.Normal)
              .fontColor(this.placement === 'BEFORE' ?
                $r('app.color.white') : $r('app.color.primary'))
              .backgroundColor(this.placement === 'BEFORE' ?
                $r('app.color.primary') : $r('app.color.primary_soft'))
              .height(44)
              .layoutWeight(1)
              .borderRadius(12)
              .enabled(this.phase === CaptureUiPhase.IDLE)
              .onClick(() => { this.onPlacementChange('BEFORE'); })
            Button($r('app.string.insert_after'))
              .type(ButtonType.Normal)
              .fontColor(this.placement === 'AFTER' ?
                $r('app.color.white') : $r('app.color.primary'))
              .backgroundColor(this.placement === 'AFTER' ?
                $r('app.color.primary') : $r('app.color.primary_soft'))
              .height(44)
              .layoutWeight(1)
              .borderRadius(12)
              .enabled(this.phase === CaptureUiPhase.IDLE)
              .onClick(() => { this.onPlacementChange('AFTER'); })
          }
          .width('100%')

          Text($r('app.string.insert_recognition_hint'))
            .fontSize(14)
            .fontColor($r('app.color.text_secondary'))
            .lineHeight(22)
            .width('100%')
        }
        .width('100%')
        .padding({ left: 20, right: 20, bottom: 20 })
      }
      .layoutWeight(1)
      .width('100%')

      if (this.phase === CaptureUiPhase.IDLE) {
        Button($r('app.string.start_insert_recording'))
          .type(ButtonType.Capsule)
          .fontColor($r('app.color.white'))
          .backgroundColor($r('app.color.primary'))
          .height($r('app.float.button_height'))
          .width('calc(100% - 40vp)')
          .margin({ bottom: 20 })
          .onClick(this.onStart)
      } else if (this.phase === CaptureUiPhase.COUNTDOWN) {
        Column({ space: 10 }) {
          Text($r('app.string.capture_countdown_title'))
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_secondary'))
          Text(this.countdownValue.toString())
            .fontSize(64)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.primary'))
          Button($r('app.string.cancel_insert_recording'))
            .type(ButtonType.Normal)
            .fontColor($r('app.color.text_secondary'))
            .backgroundColor($r('app.color.surface_muted'))
            .height(44)
            .width('100%')
            .borderRadius(12)
            .onClick(this.onCancel)
        }
        .width('calc(100% - 40vp)')
        .padding(16)
        .margin({ bottom: 20 })
        .backgroundColor($r('app.color.surface'))
        .borderRadius(16)
      } else if (this.phase === CaptureUiPhase.STARTING) {
        Column({ space: 10 }) {
          Text($r('app.string.insert_recognizing'))
            .fontSize(18)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.primary'))
          LoadingProgress()
            .width(36)
            .height(36)
            .color($r('app.color.primary'))
        }
        .width('calc(100% - 40vp)')
        .padding(18)
        .margin({ bottom: 20 })
        .backgroundColor($r('app.color.surface'))
        .borderRadius(16)
      } else {
        Column({ space: 10 }) {
          Text($r('app.string.insert_recording_active'))
            .fontSize(18)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.danger'))
          Text(this.durationText)
            .fontSize(30)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.text_primary'))
          Button($r('app.string.stop_save_insert'))
            .type(ButtonType.Capsule)
            .fontColor($r('app.color.white'))
            .backgroundColor($r('app.color.primary'))
            .height($r('app.float.button_height'))
            .width('100%')
            .onClick(this.onStop)
          Button($r('app.string.cancel_insert_recording'))
            .type(ButtonType.Normal)
            .fontColor($r('app.color.text_secondary'))
            .backgroundColor($r('app.color.surface_muted'))
            .height(44)
            .width('100%')
            .borderRadius(12)
            .onClick(this.onCancel)
        }
        .width('calc(100% - 40vp)')
        .margin({ bottom: 20 })
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page_background'))
  }
}
