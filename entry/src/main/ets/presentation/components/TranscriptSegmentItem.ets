import { SegmentItemUiModel } from '../state/AudioPatchUiState';

@Component
export struct TranscriptSegmentItem {
  @Prop item: SegmentItemUiModel = new SegmentItemUiModel('', 0, '', '', false, false);
  @Prop selected: boolean = false;
  @Prop playing: boolean = false;
  onSelect: (item: SegmentItemUiModel) => void = () => {};
  onUndoText: (segmentId: string) => void = () => {};

  build() {
    Row({ space: 12 }) {
      Text(this.item.order.toString().padStart(2, '0'))
        .fontSize(11)
        .fontColor($r('app.color.text_tertiary'))
        .width(24)
        .alignSelf(ItemAlign.Start)
        .margin({ top: 3 })

      Column({ space: 8 }) {
        Text(this.item.text)
          .fontSize(16)
          .fontColor($r('app.color.text_primary'))
          .lineHeight(27)
          .width('100%')
        Row({ space: 8 }) {
          Text(this.item.rangeText)
            .fontSize(11)
            .fontColor($r('app.color.text_tertiary'))
          Text(this.item.usesReplacement ? $r('app.string.replacement_audio') : $r('app.string.source_audio'))
            .fontSize(11)
            .fontColor($r('app.color.primary_text'))
          if (this.playing) {
            Text($r('app.string.segment_preview_playing'))
              .fontSize(11)
              .fontColor($r('app.color.primary'))
          }
        }
        .width('100%')
        Button($r('app.string.undo_text_change'))
          .type(ButtonType.Normal)
          .fontSize(12)
          .fontColor(this.item.canUndoText ? $r('app.color.primary') : $r('app.color.text_tertiary'))
          .backgroundColor($r('app.color.surface_muted'))
          .enabled(this.item.canUndoText)
          .height(34)
          .borderRadius(9)
          .onClick(() => {
            this.onUndoText(this.item.id);
          })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .padding(14)
    .borderRadius(14)
    .backgroundColor(this.selected ? $r('app.color.primary_soft') : $r('app.color.surface'))
    .border({
      width: this.selected ? 2 : 1,
      color: this.selected ? $r('app.color.primary') : $r('app.color.divider')
    })
    .onClick(() => {
      this.onSelect(this.item);
    })
  }
}
