import { AppHeader } from '../components/AppHeader';
import { ProjectSummaryUiModel } from '../state/AudioPatchUiState';

@Component
export struct ProjectListPage {
  @Prop projects: ProjectSummaryUiModel[] = [];
  @Prop busy: boolean = false;
  @State pendingDeleteProjectId: string = '';
  onCreateProject: () => void = () => {};
  onOpenProject: (projectId: string) => void = () => {};
  onDeleteProject: (projectId: string) => void = () => {};
  onOpenStorage: () => void = () => {};

  private phaseLabel(phase: string): ResourceStr {
    if (phase === 'ACQUIRING_SOURCE') {
      return $r('app.string.project_phase_acquiring');
    }
    if (phase === 'SOURCE_READY') {
      return $r('app.string.project_phase_source_ready');
    }
    if (phase === 'RECOGNIZING') {
      return $r('app.string.project_phase_recognizing');
    }
    if (phase === 'EDITABLE') {
      return $r('app.string.project_phase_editable');
    }
    if (phase === 'RECOVERY_REQUIRED') {
      return $r('app.string.project_phase_recovery');
    }
    return $r('app.string.project_phase_new');
  }

  build() {
    Column() {
      AppHeader({
        title: $r('app.string.app_name'),
        showAction: true,
        actionLabel: $r('app.string.project_storage'),
        onAction: this.onOpenStorage
      })

      Scroll() {
        Column({ space: 16 }) {
          Column({ space: 12 }) {
            Text($r('app.string.offline_badge'))
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('app.color.primary_text'))
              .padding({ left: 10, right: 10, top: 5, bottom: 5 })
              .backgroundColor($r('app.color.primary_soft'))
              .borderRadius(12)
              .alignSelf(ItemAlign.Start)
            Text($r('app.string.project_list_tagline'))
              .fontSize(28)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.text_primary'))
              .lineHeight(38)
              .width('100%')
            Text($r('app.string.project_list_subtitle'))
              .fontSize(15)
              .fontColor($r('app.color.text_secondary'))
              .lineHeight(23)
              .width('100%')
          }
          .width('100%')
          .padding(20)
          .backgroundColor($r('app.color.surface'))
          .borderRadius(18)

          Button($r('app.string.new_project'))
            .type(ButtonType.Capsule)
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.white'))
            .backgroundColor($r('app.color.primary'))
            .enabled(!this.busy)
            .width('100%')
            .height($r('app.float.button_height'))
            .onClick(this.onCreateProject)

          if (this.projects.length === 0) {
            Column({ space: 10 }) {
              Text($r('app.string.empty_projects_title'))
                .fontSize(18)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('app.color.text_primary'))
              Text($r('app.string.empty_projects_body'))
                .fontSize(14)
                .fontColor($r('app.color.text_secondary'))
                .lineHeight(22)
                .textAlign(TextAlign.Center)
            }
            .width('100%')
            .padding({ left: 28, right: 28, top: 34, bottom: 34 })
          } else {
            ForEach(this.projects, (project: ProjectSummaryUiModel) => {
              Column({ space: 12 }) {
                Row({ space: 12 }) {
                  Column({ space: 8 }) {
                    Text(project.name)
                      .fontSize(17)
                      .fontWeight(FontWeight.Medium)
                      .fontColor($r('app.color.text_primary'))
                      .width('100%')
                    Row({ space: 12 }) {
                      Text(this.phaseLabel(project.phase))
                        .fontSize(12)
                        .fontColor($r('app.color.text_secondary'))
                      Text(project.updatedAtText)
                        .fontSize(12)
                        .fontColor($r('app.color.text_tertiary'))
                    }
                    .width('100%')
                  }
                  .layoutWeight(1)
                  .onClick(() => {
                    if (!this.busy && this.pendingDeleteProjectId.length === 0) {
                      this.onOpenProject(project.id);
                    }
                  })

                  Button($r('app.string.delete_project'))
                    .type(ButtonType.Capsule)
                    .fontSize(13)
                    .fontColor($r('app.color.danger'))
                    .backgroundColor($r('app.color.danger_soft'))
                    .enabled(!this.busy)
                    .height(38)
                    .onClick(() => {
                      this.pendingDeleteProjectId = project.id;
                    })
                }
                .width('100%')
                .alignItems(VerticalAlign.Center)

                if (this.pendingDeleteProjectId === project.id) {
                  Divider()
                    .color($r('app.color.divider'))
                  Column({ space: 8 }) {
                    Text($r('app.string.delete_project_title', project.name))
                      .fontSize(16)
                      .fontWeight(FontWeight.Medium)
                      .fontColor($r('app.color.text_primary'))
                      .width('100%')
                    Text($r('app.string.delete_project_body'))
                      .fontSize(13)
                      .fontColor($r('app.color.text_secondary'))
                      .lineHeight(20)
                      .width('100%')
                    Row({ space: 10 }) {
                      Button($r('app.string.cancel'))
                        .type(ButtonType.Capsule)
                        .fontColor($r('app.color.text_secondary'))
                        .backgroundColor($r('app.color.surface_muted'))
                        .enabled(!this.busy)
                        .layoutWeight(1)
                        .height(42)
                        .onClick(() => {
                          this.pendingDeleteProjectId = '';
                        })
                      Button(this.busy ? $r('app.string.deleting_project') :
                        $r('app.string.confirm_delete_project'))
                        .type(ButtonType.Capsule)
                        .fontColor($r('app.color.white'))
                        .backgroundColor($r('app.color.danger'))
                        .enabled(!this.busy)
                        .layoutWeight(1)
                        .height(42)
                        .onClick(() => {
                          this.onDeleteProject(project.id);
                        })
                    }
                    .width('100%')
                  }
                  .width('100%')
                }
              }
              .width('100%')
              .padding(16)
              .backgroundColor($r('app.color.surface'))
              .border({ width: 1, color: $r('app.color.divider') })
              .borderRadius(15)
            }, (project: ProjectSummaryUiModel) => project.id)
          }
        }
        .width('100%')
        .padding({ left: 20, right: 20, bottom: 28 })
      }
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('app.color.page_background'))
  }
}
