# AudioPatch

AudioPatch 是一个完全离线的 HarmonyOS 音频局部重录应用。用户先连续录制或导入完整音频，应用把语音整理为带时间范围的句段；用户选择一句进行补录，新的录音作为独立候选保存，只有明确采用后才进入成片时间轴。源录音在整个编辑过程中保持不变。

## 技术基线

- ArkTS、ArkUI、Stage 模型
- `compatibleSdkVersion: 6.0.0(20)`
- Phone、Tablet
- 应用私有目录持久化；模块未申请网络权限
- 官方 `AVRecorder`、`AudioViewPicker`、`AVMetadataExtractor`、Core Speech Kit、
  `AudioRenderer`、Native AVCodec、`fileIo`、权限与 SHA-256 API

## 已实现流程

1. 创建“完整录制”或“导入音频”项目，可选填写提纲和专业词。
2. 使用 `AVRecorder` 完成开始、暂停、继续、停止和 AAC/M4A 文件写入。
3. 使用系统音频选择器导入文件，并复制到项目私有目录。
4. 使用 `AVMetadataExtractor` 校验音轨、时长、采样率、声道、编码和文件大小，随后计算 SHA-256 并封存不可变源资产。
5. Native AVCodec 将源资产规范化为共享 S16LE PCM；本地能量 VAD 生成真实短语范围，Core Speech Kit 在离线模式下识别每个范围。公开 API 不提供置信度，因此识别句段全部进入人工审核。
6. 应用层支持句段改字、边界调整、相邻合并、按词元拆分、手动建段、逐句人工确认和最近一次编辑撤销；全部修改通过 expected HEAD 与 CAS 写入新修订。当前页面已接通改字、手动建段、逐句确认和撤销。
7. 支持选中句段后局部补录。每次录音生成独立 `REPLACEMENT_RAW` 资产和候选版本，候选绑定 `segmentId + rangeRevision`；用户可以采用候选或恢复原音。
8. 预览与导出共用确定性的 `RenderManifest`。Native 渲染器执行帧级裁切、静音、增益与短淡入淡出；预览通过 `AudioRenderer` 播放同一清单生成的 WAV，导出通过 `DocumentViewPicker` 发布 WAV。
9. 项目、资产目录、识别产物、修订、操作回执、检查点和导出记录均保存在应用私有目录，应用启动后可恢复项目。

## 华为能力接入状态

| 能力 | 实现 | 状态 |
| --- | --- | --- |
| 离线普通话识别 | Core Speech Kit `speechRecognizer`，16 kHz/16 bit/单声道 PCM，640 字节分块 | 已接通，待目标手机验证离线模型与回调顺序 |
| 短语时间范围 | 规范化 PCM 上的本地能量 VAD，范围映射回源资产原生帧 | 已接通；不生成虚假词级时间戳 |
| 压缩音频解码 | Native `OH_AVSource`、`OH_AVDemuxer`、`OH_AudioCodec` | 已接通，具体格式取决于目标手机系统解码器 |
| 时间轴试听 | `RenderManifest` → WAV → `AudioRenderer` | 已接通 |
| 本地导出 | `RenderManifest` → WAV，`DocumentViewPicker` 发布 | 已接通 |
| 小艺词级时间戳与置信度 | `XiaoyiTimedAlignmentAdapter` | API 20 未找到公开调用协议，正式运行路径不调用该适配器 |

Core Speech 的公开 `SpeechRecognitionResult` 只有文本与完成状态。AudioPatch 使用 VAD 得到可验证的短语时间范围，将置信度标记为不可用并要求逐句人工确认。`XiaoyiTimedAlignmentAdapter` 保留唯一的 `TODO(HUAWEI_API)`，用于未来替换为公开的小艺词级时间对齐能力。

官方资料：

- [使用 AVRecorder 录制音频](https://developer.huawei.com/consumer/cn/doc/harmonyos-guides/using-avrecorder-for-recording)
- [使用 AVMetadataExtractor 提取音视频元数据](https://developer.huawei.com/consumer/cn/doc/doccenter-capabilities/avmetadataextractor)
- [Core Speech Kit](https://developer.huawei.com/consumer/cn/sdk/core-speech-kit/)
- [使用 AudioRenderer 播放 PCM](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-Guides/using-audiorenderer-for-playback)
- [Native AudioCodec](https://developer.huawei.com/consumer/cn/doc/harmonyos-references/capi-native-avcodec-audiocodec-h)

## 目录

```text
entry/src/main/ets/
├── domain/          # 句段、补录、修订、审核与渲染清单规则
├── application/     # 录音、导入、识别、编辑、补录、预览、导出用例
├── infrastructure/  # HarmonyOS 官方 API 与本地文件持久化适配器
├── composition/     # 依赖装配与服务注册
├── presentation/    # ArkUI 页面、组件、状态与 ViewModel
└── pages/           # 应用入口页面
```

## 构建与验证

首次克隆后，在项目根目录运行以下命令生成本地构建配置。已有配置会保留。

```bash
cp -n build-profile.example.json5 build-profile.json5
```

模板使用 SDK 6.0.0（API 20），默认不含签名。需要真机签名时，在 DevEco Studio 中配置本地证书。根目录的 `build-profile.json5` 由 Git 忽略，模块配置 `entry/build-profile.json5` 仍由 Git 跟踪。

当前仓库上级目录包含中文字符，Hvigor 命令行会拒绝该路径。将工程同步到 ASCII 临时路径后构建：

```bash
rsync -a --delete \
  --exclude .git --exclude .hvigor --exclude oh_modules --exclude build \
  ./ /tmp/AudioPatchBuild/

cd /tmp/AudioPatchBuild

DEVECO_SDK_HOME='/Applications/DevEco-Studio 26.0.app/Contents/sdk' \
  '/Applications/DevEco-Studio 26.0.app/Contents/tools/hvigor/bin/hvigorw' \
  --mode module -p product=default -p module=entry@default \
  clean assembleHap --no-daemon
```

参考测试：

```bash
node tests/domain-reference.cjs
node tests/application-edit-reference.cjs
node tests/application-replacement-reference.cjs
node tests/presentation-flow-reference.cjs
node tests/speech-recognition-reference.cjs
```

当前验证结果：五组参考测试通过，API 20 ArkTS、Native C++、资源编译与 `assembleHap` 均成功。未配置签名，构建产物为 unsigned HAP。`tests/prototype.cjs` 需要另行安装 Playwright，未纳入当前工程构建。
