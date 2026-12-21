@Component
export struct AudioTimelineStrip {
  hasTimeline: boolean = false;

  build() {
    Column({ space: 8 }) {
      Row() {
        Text($r('app.string.timeline_source_label'))
          .fontSize(11)
          .fontColor('#B5BBC1')
        Blank()
        Text(this.hasTimeline ? $r('app.string.source_audio') : $r('app.string.status_idle'))
          .fontSize(11)
          .fontColor('#7D858C')
      }
      .width('100%')

      Row() {
        Rect()
          .width(this.hasTimeline ? '100%' : '28%')
          .height(20)
          .fill($r('app.color.timeline_source'))
          .radius(4)
      }
      .width('100%')
      .height(20)
      .backgroundColor('#2A3036')
      .borderRadius(4)

      Text($r('app.string.timeline_film_label'))
        .fontSize(11)
        .fontColor('#B5BBC1')
        .width('100%')

      Row() {
        Rect()
          .width(this.hasTimeline ? '100%' : '0%')
          .height(24)
          .fill($r('app.color.primary'))
          .radius(4)
      }
      .width('100%')
      .height(24)
      .backgroundColor('#2A3036')
      .borderRadius(4)
    }
    .width('100%')
    .padding(14)
    .backgroundColor($r('app.color.timeline_background'))
    .borderRadius(14)
  }
}
