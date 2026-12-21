import { AppHeader } from '../components/AppHeader';
import { PlaybackUiPhase, SegmentItemUiModel } from '../state/AudioPatchUiState';

@Component
export struct PreviewPage {
  @Prop playbackPhase: PlaybackUiPhase = PlaybackUiPhase.IDLE;
  @Prop segments: SegmentItemUiModel[] = [];
  @Prop playingSegmentId: string = '';
  onBack: () => void = () => {};
  onPlayFilm: () => void = () => {};
  onCompareSource: () => void = () => {};
  onExport: () => void = () => {};

  build() {
    Column() {
      AppHeader({
        title: $r('app.string.preview_title'),
        showBack: true,
        onBack: this.onBack
      })

      Column({ space: 16 }) {
        Text(this.playbackPhase === PlaybackUiPhase.PLAYING ?
          $r('app.string.playback_playing') : $r('app.string.playback_idle'))
          .fontSize(13)
          .fontColor($r('app.color.text_secondary'))
          .width('100%')
        List({ space: 10 }) {
          ForEach(this.segments, (segment: SegmentItemUiModel) => {
            ListItem() {
              Row({ space: 12 }) {
                Text(segment.order.toString().padStart(2, '0'))
                  .fontSize(12)
                  .fontColor($r('app.color.text_tertiary'))
                  .alignSelf(ItemAlign.Start)
                  .margin({ top: 4 })
                Column({ space: 8 }) {
                  Text(segment.text)
                    .fontSize(17)
                    .lineHeight(28)
                    .fontWeight(segment.id === this.playingSegmentId ?
                      FontWeight.Medium : FontWeight.Normal)
                    .fontColor(segment.id === this.playingSegmentId ?
                      $r('app.color.primary') : $r('app.color.text_primary'))
                    .width('100%')
                  Text(segment.rangeText)
                    .fontSize(12)
                    .fontColor($r('app.color.text_secondary'))
                    .width('100%')
                }
                .layoutWeight(1)
              }
              .padding(16)
              .width('100%')
              .borderRadius(14)
              .backgroundColor(segment.id === this.playingSegmentId ?
                $r('app.color.primary_soft') : $r('app.color.surface'))
              .border({
                width: segment.id === this.playingSegmentId ? 2 : 1,
                color: segment.id === this.playingSegmentId ?
                  $r('app.color.primary') : $r('app.color.divider')
              })
            }
          }, (segment: SegmentItemUiModel) => segment.id + ':' + segment.text + ':' +
            segment.rangeText + ':' + (segment.id === this.playingSegmentId).toString())
        }
        .layoutWeight(1)
        .width('100%')
        Button(this.playbackPhase === PlaybackUiPhase.PLAYING ?
          $r('app.string.pause_playback') : $r('app.string.play_film'))
          .type(ButtonType.Capsule)
          .fontColor($r('app.color.primary'))
          .backgroundColor($r('app.color.primary_soft'))
          .height($r('app.float.button_height'))
          .width('100%')
          .enabled(this.playbackPhase !== PlaybackUiPhase.OPENING)
          .onClick(this.onPlayFilm)
        Button($r('app.string.compare_source'))
          .type(ButtonType.Capsule)
          .fontColor($r('app.color.primary'))
          .backgroundColor($r('app.color.primary_soft'))
          .height(48)
          .width('100%')
          .onClick(this.onCompareSource)
        Button($r('app.string.export_audio'))
          .type(ButtonType.Capsule)
          .fontSize(17)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.white'))
          .backgroundColor($r('app.color.primary'))
          .height($r('app.float.button_height'))
          .width('100%')
          .onClick(this.onExport)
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
