import { hilog } from '@kit.PerformanceAnalysisKit';
import { repairJson } from 'textkit';

const DOMAIN: number = 0x0000;
const TAG: string = 'JsonER';

const C_BG: string = '#07141C';
const C_PANEL: string = '#0E222B';
const C_PANEL_DEEP: string = '#081922';
const C_LINE: string = '#1E3D47';
const C_TEXT: string = '#E8F4F0';
const C_MUTED: string = '#88A6A3';
const C_MINT: string = '#4FE0B5';
const C_AMBER: string = '#FFC857';
const C_CORAL: string = '#FF7A6B';
const C_SKY: string = '#5BC8FF';

interface PresetCase {
  label: string;
  hint: string;
  text: string;
}

interface CaseResult {
  label: string;
  before: number;
  after: number;
  ok: boolean;
}

@Component
struct VitalCard {
  @Prop label: string = '';
  @Prop value: string = '';
  @Prop unit: string = '';
  @Prop note: string = '';
  @Prop accent: string = '#4FE0B5';

  build() {
    Column({ space: 4 }) {
      Text(this.label)
        .fontSize(8.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(C_MUTED)
        .letterSpacing(0.8)
      Row({ space: 4 }) {
        Text(this.value)
          .fontSize(19)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.accent)
          .maxLines(1)
        if (this.unit.length > 0) {
          Text(this.unit)
            .fontSize(9)
            .fontColor(C_MUTED)
            .margin({ bottom: 3 })
        }
      }
      .alignItems(VerticalAlign.Bottom)
      Text(this.note)
        .fontSize(8.5)
        .fontColor(C_MUTED)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ left: 12, right: 12, top: 11, bottom: 11 })
    .backgroundColor(C_PANEL)
    .borderRadius(13)
    .border({ width: 1, color: C_LINE })
    .layoutWeight(1)
  }
}

@Component
struct PipeNode {
  @Prop tag: string = '';
  @Prop title: string = '';
  @Prop sub: string = '';
  @Prop accent: string = '#4FE0B5';

  build() {
    Column({ space: 4 }) {
      Text(this.tag)
        .fontSize(7.5)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.accent)
        .letterSpacing(0.9)
      Text(this.title)
        .fontSize(11)
        .fontWeight(FontWeight.Bold)
        .fontColor(C_TEXT)
        .maxLines(1)
      Text(this.sub)
        .fontSize(8.5)
        .fontColor(C_MUTED)
        .lineHeight(12)
        .maxLines(2)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding(10)
    .backgroundColor('#0B1D26')
    .borderRadius(12)
    .border({ width: 1, color: '#1B3A44' })
    .layoutWeight(1)
  }
}

@Component
struct CaseRow {
  @Prop index: number = 0;
  @Prop label: string = '';
  @Prop before: number = 0;
  @Prop after: number = 0;
  @Prop ok: boolean = true;

  build() {
    Row({ space: 10 }) {
      Text('0' + (this.index + 1).toString())
        .fontSize(9)
        .fontWeight(FontWeight.Bold)
        .fontColor(C_MUTED)
        .width(18)
      Text(this.label)
        .fontSize(11)
        .fontColor(C_TEXT)
        .layoutWeight(1)
      Text(this.before.toString() + ' → ' + this.after.toString())
        .fontSize(9.5)
        .fontFamily('monospace')
        .fontColor(C_MUTED)
        .width(72)
      Text(this.ok ? '通过' : '失败')
        .fontSize(9)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.ok ? C_MINT : C_CORAL)
        .width(28)
        .textAlign(TextAlign.End)
    }
    .width('100%')
    .padding({ top: 9, bottom: 9 })
    .border({ width: { bottom: 1 }, color: '#17333D' })
  }
}

@Entry
@Component
struct Index {
  private readonly presets: PresetCase[] = [
    {
      label: '缺引号',
      hint: '单引号 + Python 常量',
      text: "{name: 'Json ER', level: 3, open: True, note: None}"
    },
    {
      label: '尾逗号',
      hint: '数组和对象各多一个逗号',
      text: '{"beds": 12, "waiting": [3, 2,], "triage": "green",}'
    },
    {
      label: '行注释',
      hint: '带 // 注释的夜间记录',
      text: '{\n  // 夜间急诊记录\n  "id": "ER-09",\n  "tags": ["json", "repair",]\n}'
    },
    {
      label: '半截数组',
      hint: '括号没有闭合',
      text: '{"patient": {"name": "Lin", "age": 27}, "symptoms": ["fever", "cough"'
    },
    {
      label: '多段 JSON',
      hint: '两段对象粘在一起',
      text: '{"a": 1}\n{"b": 2}'
    }
  ];

  @State inputText: string = '';
  @State outputText: string = '';
  @State errorText: string = '';
  @State hasResult: boolean = false;
  @State validJson: boolean = false;
  @State activePreset: number = 0;
  @State netDelta: number = 0;
  @State firstLine: number = 1;
  @State firstCol: number = 1;
  @State beforeSnippet: string = '';
  @State afterSnippet: string = '';
  @State benchAvgMs: number = 0;
  @State benchTotalMs: number = 0;
  @State benchRounds: number = 1000;
  @State caseResults: CaseResult[] = [];

  aboutToAppear(): void {
    this.inputText = this.presets[0].text;
    this.runRepair();
    this.runBenchmark();
    this.runCaseBoard();
  }

  private loadPreset(index: number): void {
    this.activePreset = index;
    this.inputText = this.presets[index].text;
    this.runRepair();
  }

  private runRepair(): void {
    if (this.inputText.trim().length === 0) {
      this.hasResult = false;
      this.validJson = false;
      this.outputText = '';
      this.errorText = '标本为空：先往输入框里放一段 JSON。';
      return;
    }
    const started: number = Date.now();
    try {
      const repaired: string = repairJson(this.inputText);
      const elapsed: number = Date.now() - started;
      let valid: boolean = false;
      let parseMessage: string = '';
      try {
        JSON.parse(repaired);
        valid = true;
      } catch (err) {
        if (err instanceof Error) {
          parseMessage = err.message;
        }
      }
      this.outputText = repaired;
      this.validJson = valid;
      this.hasResult = true;
      this.errorText = valid ? '' : ('修复结果仍无法解析：' + parseMessage);
      this.netDelta = repaired.length - this.inputText.length;
      this.updatePatchInfo(this.inputText, repaired);
      hilog.info(DOMAIN, TAG,
        'repair in=%{public}d out=%{public}d delta=%{public}d valid=%{public}s cost=%{public}dms',
        this.inputText.length, repaired.length, this.netDelta, valid.toString(), elapsed);
    } catch (err) {
      this.hasResult = false;
      this.validJson = false;
      this.outputText = '';
      if (err instanceof Error) {
        this.errorText = '抢救失败：' + err.message;
      } else {
        this.errorText = '抢救失败：上游抛出了无法识别的异常。';
      }
      hilog.error(DOMAIN, TAG, 'repair failed: %{public}s', this.errorText);
    }
  }

  private updatePatchInfo(before: string, after: string): void {
    const limit: number = Math.min(before.length, after.length);
    let pos: number = 0;
    while (pos < limit && before.charAt(pos) === after.charAt(pos)) {
      pos++;
    }
    let line: number = 1;
    let col: number = 1;
    for (let i = 0; i < pos; i++) {
      if (before.charAt(i) === '\n') {
        line++;
        col = 1;
      } else {
        col++;
      }
    }
    this.firstLine = line;
    this.firstCol = col;

    const start: number = Math.max(0, pos - 12);
    const beforeEnd: number = Math.min(before.length, pos + 26);
    const afterEnd: number = Math.min(after.length, pos + 26);
    this.beforeSnippet = (start > 0 ? '…' : '') +
      before.substring(start, beforeEnd).split('\n').join('↵') +
      (beforeEnd < before.length ? '…' : '');
    this.afterSnippet = (start > 0 ? '…' : '') +
      after.substring(start, afterEnd).split('\n').join('↵') +
      (afterEnd < after.length ? '…' : '');
  }

  private runBenchmark(): void {
    const sample: string = this.presets[0].text;
    const rounds: number = this.benchRounds;
    const started: number = Date.now();
    let sink: number = 0;
    for (let i = 0; i < rounds; i++) {
      const out: string = repairJson(sample);
      sink += out.length;
    }
    const total: number = Date.now() - started;
    this.benchTotalMs = total;
    this.benchAvgMs = total / rounds;
    hilog.info(DOMAIN, TAG,
      'benchmark rounds=%{public}d total=%{public}dms avg=%{public}sms sink=%{public}d',
      rounds, total, this.benchAvgMs.toFixed(3), sink);
  }

  private runCaseBoard(): void {
    const list: CaseResult[] = [];
    for (let i = 0; i < this.presets.length; i++) {
      const item: PresetCase = this.presets[i];
      let ok: boolean = false;
      let afterLen: number = item.text.length;
      try {
        const out: string = repairJson(item.text);
        JSON.parse(out);
        ok = true;
        afterLen = out.length;
      } catch (err) {
        ok = false;
      }
      list.push({
        label: item.label,
        before: item.text.length,
        after: afterLen,
        ok: ok
      });
    }
    this.caseResults = list;
  }

  build() {
    Stack({ alignContent: Alignment.TopStart }) {
      Column()
        .width('100%')
        .height('100%')
        .backgroundColor(C_BG)

      Scroll() {
        Column() {
          // 顶部监护台标识
          Row() {
            Stack() {
              Text('ER')
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor('#06171A')
            }
            .width(42)
            .height(42)
            .borderRadius(12)
            .backgroundColor(C_MINT)

            Column({ space: 2 }) {
              Text('JSON 急诊室')
                .fontSize(19)
                .fontWeight(FontWeight.Bold)
                .fontColor(C_TEXT)
              Text('TRIAGE 09 / JSONREPAIR 3.15.0')
                .fontSize(8.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(C_MUTED)
                .letterSpacing(1.1)
            }
            .alignItems(HorizontalAlign.Start)
            .margin({ left: 10 })
            .layoutWeight(1)

            Row({ space: 5 }) {
              Text('●')
                .fontSize(7)
                .fontColor(C_MINT)
              Text('ON-DEVICE')
                .fontSize(8.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(C_MINT)
                .letterSpacing(0.7)
            }
            .padding({ left: 9, right: 9, top: 6, bottom: 6 })
            .borderRadius(18)
            .backgroundColor('#102D34')
            .border({ width: 1, color: '#1E4A4F' })
          }
          .width('100%')

          Divider()
            .strokeWidth(1)
            .color(C_LINE)
            .width('100%')
            .margin({ top: 16, bottom: 16 })

          // 主标题
          Text('SYMPTOM / 症状')
            .fontSize(9)
            .fontWeight(FontWeight.Bold)
            .fontColor(C_MINT)
            .letterSpacing(1.6)
          Text('把一段坏掉的 JSON，\n抬进抢救室')
            .fontSize(27)
            .fontWeight(FontWeight.Bold)
            .fontColor(C_TEXT)
            .lineHeight(36)
            .margin({ top: 8 })
            .width('100%')
          Text('粘贴残缺的配置、日志或接口返回。HAR 里的 jsonrepair 会补引号、去尾逗号、收括号，再由页面用 JSON.parse 复核，确认交还给业务的是一段能读的 JSON。')
            .fontSize(11.5)
            .fontColor(C_MUTED)
            .lineHeight(19)
            .margin({ top: 8 })
            .width('100%')

          // 样本切换
          Row() {
            Text('样本库 / PRESETS')
              .fontSize(9)
              .fontWeight(FontWeight.Bold)
              .fontColor(C_MUTED)
              .letterSpacing(1.0)
            Text('点一下换一份标本')
              .fontSize(9)
              .fontColor('#5F7F7D')
          }
          .width('100%')
          .justifyContent(FlexAlign.SpaceBetween)
          .margin({ top: 18 })

          Scroll() {
            Row({ space: 8 }) {
              ForEach(this.presets, (item: PresetCase, index: number) => {
                Text(item.label)
                  .fontSize(10.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.activePreset === index ? '#06171A' : C_TEXT)
                  .padding({ left: 10, right: 10, top: 7, bottom: 7 })
                  .borderRadius(18)
                  .backgroundColor(this.activePreset === index ? C_MINT : '#0E222B')
                  .border({ width: 1, color: this.activePreset === index ? C_MINT : C_LINE })
                  .onClick(() => {
                    this.loadPreset(index);
                  })
              }, (item: PresetCase) => item.label)
            }
            .padding({ right: 18 })
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .width('100%')
          .margin({ top: 9 })

          // 输入卡片
          Column() {
            Row() {
              Text('01 / 原始标本')
                .fontSize(9)
                .fontWeight(FontWeight.Bold)
                .fontColor(C_MINT)
                .letterSpacing(1.1)
              Blank()
              Text(this.inputText.length.toString() + ' chars')
                .fontSize(9)
                .fontFamily('monospace')
                .fontColor(C_MUTED)
            }
            .width('100%')

            TextArea({ text: this.inputText, placeholder: '在这里粘贴一段不合法的 JSON…' })
              .fontSize(12)
              .fontFamily('monospace')
              .fontColor('#D9EFE8')
              .placeholderColor('#516F6C')
              .caretColor(C_MINT)
              .backgroundColor(C_PANEL_DEEP)
              .borderRadius(10)
              .border({ width: 1, color: '#173642' })
              .padding(12)
              .width('100%')
              .height(154)
              .margin({ top: 10 })
              .onChange((value: string) => {
                this.inputText = value;
                if (this.activePreset >= 0 && value !== this.presets[this.activePreset].text) {
                  this.activePreset = -1;
                }
              })

            Text('当前标本：' + (this.activePreset >= 0 ? this.presets[this.activePreset].hint : '手工编辑，未选样本'))
              .fontSize(9.5)
              .fontColor('#6F8F8C')
              .margin({ top: 9 })
          }
          .width('100%')
          .padding(14)
          .backgroundColor(C_PANEL)
          .borderRadius(16)
          .border({ width: 1, color: C_LINE })
          .margin({ top: 12 })

          Button() {
            Row({ space: 8 }) {
              Text('↻')
                .fontSize(16)
                .fontWeight(FontWeight.Bold)
                .fontColor('#06171A')
              Text('开始抢救')
                .fontSize(15)
                .fontWeight(FontWeight.Bold)
                .fontColor('#06171A')
              Text('→')
                .fontSize(15)
                .fontWeight(FontWeight.Bold)
                .fontColor('#06171A')
            }
          }
          .width('100%')
          .height(50)
          .backgroundColor(C_MINT)
          .borderRadius(14)
          .margin({ top: 12 })
          .onClick(() => {
            this.runRepair();
          })

          Text('可处理：缺引号 · 单引号 · 尾逗号 · 行注释 · Python 常量 · 截断')
            .fontSize(9)
            .fontColor('#5F7F7D')
            .width('100%')
            .textAlign(TextAlign.Center)
            .margin({ top: 9 })

          // 修复输出
          Column() {
            Row() {
              Text('02 / 修复输出')
                .fontSize(9)
                .fontWeight(FontWeight.Bold)
                .fontColor(C_MINT)
                .letterSpacing(1.1)
              Blank()
              Text(this.hasResult && this.validJson ? 'VALID JSON' : (this.hasResult ? 'CHECK FAILED' : 'NO RESULT'))
                .fontSize(8)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.hasResult && this.validJson ? C_MINT : C_CORAL)
                .letterSpacing(0.8)
                .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                .borderRadius(10)
                .backgroundColor(this.hasResult && this.validJson ? '#123B35' : '#351E1B')
            }
            .width('100%')

            if (this.hasResult) {
              Text(this.outputText)
                .fontSize(12)
                .fontFamily('monospace')
                .fontColor('#D8F1E8')
                .lineHeight(19)
                .width('100%')
                .margin({ top: 11 })
            } else {
              Text(this.errorText.length > 0 ? this.errorText : '等待下一次抢救…')
                .fontSize(12.5)
                .fontColor(C_CORAL)
                .lineHeight(20)
                .width('100%')
                .margin({ top: 11 })
            }
          }
          .width('100%')
          .padding(14)
          .backgroundColor(C_PANEL)
          .borderRadius(16)
          .border({ width: 1, color: this.hasResult && this.validJson ? '#1D4D49' : '#4D2E2A' })
          .margin({ top: 16 })

          // 监护读数
          Row() {
            Text('VITALS / 监护读数')
              .fontSize(9)
              .fontWeight(FontWeight.Bold)
              .fontColor(C_MUTED)
              .letterSpacing(1.0)
            Blank()
            Text(this.benchRounds.toString() + ' 次调用均值')
              .fontSize(8.5)
              .fontColor('#5F7F7D')
          }
          .width('100%')
          .margin({ top: 18 })
          .margin({ bottom: 9 })

          Row({ space: 10 }) {
            VitalCard({
              label: '单次修复耗时',
              value: this.benchAvgMs.toFixed(3),
              unit: 'ms',
              note: this.benchRounds.toString() + ' 次总耗时 ' + this.benchTotalMs.toString() + ' ms',
              accent: C_MINT
            })
            VitalCard({
              label: '字符变化',
              value: this.hasResult ? (this.inputText.length.toString() + '→' + this.outputText.length.toString()) : '—',
              unit: this.hasResult ? 'chars' : '',
              note: this.hasResult ? ('净增 ' + (this.netDelta >= 0 ? '+' : '') + this.netDelta.toString() + ' 字符') : '等待标本',
              accent: C_SKY
            })
          }
          .width('100%')

          Row({ space: 10 }) {
            VitalCard({
              label: '首个修补点',
              value: this.hasResult ? ('L' + this.firstLine.toString() + ':C' + this.firstCol.toString()) : '—',
              unit: '',
              note: '原文与修复结果开始分叉的位置',
              accent: C_AMBER
            })
            VitalCard({
              label: 'JSON 校验',
              value: this.hasResult ? (this.validJson ? '通过' : '失败') : '—',
              unit: '',
              note: this.hasResult ? (this.validJson ? 'JSON.parse 可读' : '修复结果无法解析') : '等待修复',
              accent: this.hasResult && this.validJson ? C_MINT : C_CORAL
            })
          }
          .width('100%')
          .margin({ top: 10 })

          // 第一处修补切片
          Column() {
            Row() {
              Text('PATCH / 第一处修补')
                .fontSize(9)
                .fontWeight(FontWeight.Bold)
                .fontColor(C_MINT)
                .letterSpacing(1.1)
              Blank()
              Text(this.hasResult ? ('L' + this.firstLine.toString() + ':C' + this.firstCol.toString()) : '—')
                .fontSize(9)
                .fontFamily('monospace')
                .fontColor(C_AMBER)
            }
            .width('100%')

            if (this.hasResult) {
              Column({ space: 5 }) {
                Text('BEFORE')
                  .fontSize(8)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(C_CORAL)
                  .letterSpacing(0.8)
                Text(this.beforeSnippet)
                  .fontSize(10.5)
                  .fontFamily('monospace')
                  .fontColor('#FFD0C9')
                  .lineHeight(17)
                  .width('100%')
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
              .padding(10)
              .backgroundColor('#2A1717')
              .borderRadius(10)
              .margin({ top: 10 })

              Column({ space: 5 }) {
                Text('AFTER')
                  .fontSize(8)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(C_MINT)
                  .letterSpacing(0.8)
                Text(this.afterSnippet)
                  .fontSize(10.5)
                  .fontFamily('monospace')
                  .fontColor('#CFF5E7')
                  .lineHeight(17)
                  .width('100%')
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
              .padding(10)
              .backgroundColor('#102B28')
              .borderRadius(10)
              .margin({ top: 8 })
            } else {
              Text('修复完成后，这里会标出第一处不同。')
                .fontSize(10.5)
                .fontColor(C_MUTED)
                .margin({ top: 10 })
            }
          }
          .width('100%')
          .padding(14)
          .backgroundColor(C_PANEL)
          .borderRadius(16)
          .border({ width: 1, color: C_LINE })
          .margin({ top: 12 })

          Divider()
            .strokeWidth(1)
            .color(C_LINE)
            .width('100%')
            .margin({ top: 22, bottom: 18 })

          // HAR 病历
          Text('CHART / HAR 病历')
            .fontSize(9)
            .fontWeight(FontWeight.Bold)
            .fontColor(C_MINT)
            .letterSpacing(1.6)
          Text('一个本地包，把 npm 库接进 Stage 模型')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(C_TEXT)
            .margin({ top: 7 })
            .width('100%')
          Text('textkit 是一块本地 HAR 模块。上游 jsonrepair 的源码放进 src/main/ets/vendor 以后，应用侧只认一个 repairJson(text: string): string，不直接碰内部实现。')
            .fontSize(11.5)
            .fontColor(C_MUTED)
            .lineHeight(19)
            .margin({ top: 7 })
            .width('100%')

          Row({ space: 6 }) {
            PipeNode({
              tag: 'APP LAYER',
              title: 'entry',
              sub: 'Index.ets 调 repairJson()',
              accent: C_SKY
            })
            Text('→')
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor('#4A6E6B')
            PipeNode({
              tag: 'LOCAL HAR',
              title: 'textkit',
              sub: 'file:../textkit 链接',
              accent: C_MINT
            })
            Text('→')
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor('#4A6E6B')
            PipeNode({
              tag: 'UPSTREAM',
              title: 'jsonrepair',
              sub: '3.15.0 · 3 个 TS 文件',
              accent: C_AMBER
            })
          }
          .width('100%')
          .alignItems(VerticalAlign.Center)
          .margin({ top: 14 })

          Column() {
            Row() {
              Text('包名 / 入口')
                .fontSize(9)
                .fontColor(C_MUTED)
                .width(72)
              Text('textkit@1.0.0  →  repairJson(text)')
                .fontSize(10)
                .fontFamily('monospace')
                .fontColor(C_TEXT)
                .layoutWeight(1)
            }
            .width('100%')
            .padding({ top: 9, bottom: 9 })
            .border({ width: { bottom: 1 }, color: '#17333D' })

            Row() {
              Text('上游 / 许可')
                .fontSize(9)
                .fontColor(C_MUTED)
                .width(72)
              Text('jsonrepair@3.15.0 · ISC License')
                .fontSize(10)
                .fontFamily('monospace')
                .fontColor(C_TEXT)
                .layoutWeight(1)
            }
            .width('100%')
            .padding({ top: 9, bottom: 9 })
            .border({ width: { bottom: 1 }, color: '#17333D' })

            Row() {
              Text('移植方式')
                .fontSize(9)
                .fontColor(C_MUTED)
                .width(72)
              Text('保留上游 TS 源码 + .ets 类型门面')
                .fontSize(10)
                .fontFamily('monospace')
                .fontColor(C_TEXT)
                .layoutWeight(1)
            }
            .width('100%')
            .padding({ top: 9, bottom: 9 })
          }
          .width('100%')
          .padding({ left: 13, right: 13, top: 3, bottom: 3 })
          .backgroundColor('#0B1D26')
          .borderRadius(13)
          .border({ width: 1, color: '#1B3A44' })
          .margin({ top: 12 })

          // 样本回归
          Column() {
            Row() {
              Text('样本回归 / 5 CASES')
                .fontSize(9)
                .fontWeight(FontWeight.Bold)
                .fontColor(C_MINT)
                .letterSpacing(1.0)
              Blank()
              Text('HAR 调用 + JSON.parse 复核')
                .fontSize(8.5)
                .fontColor('#5F7F7D')
            }
            .width('100%')
            .padding({ bottom: 3 })

            ForEach(this.caseResults, (item: CaseResult, index: number) => {
              CaseRow({
                index: index,
                label: item.label,
                before: item.before,
                after: item.after,
                ok: item.ok
              })
            }, (item: CaseResult) => item.label)
          }
          .width('100%')
          .padding({ left: 14, right: 14, top: 12, bottom: 4 })
          .backgroundColor(C_PANEL)
          .borderRadius(16)
          .border({ width: 1, color: C_LINE })
          .margin({ top: 12 })

          Text('JSON 急诊室 · textkit HAR 1.0.0 · jsonrepair 3.15.0 (ISC)')
            .fontSize(8.5)
            .fontColor('#4F6E6B')
            .width('100%')
            .textAlign(TextAlign.Center)
            .margin({ top: 22 })
          Text('Mate 70 Pro 模拟器 · API 20 · 所有计算留在端侧')
            .fontSize(8.5)
            .fontColor('#4F6E6B')
            .width('100%')
            .textAlign(TextAlign.Center)
            .margin({ top: 5 })
        }
        .width('100%')
        .padding({ left: 18, right: 18, top: 54, bottom: 34 })
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')
      .height('100%')
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring)

      // 状态栏遮罩：滚动时正文从这条固定底色下方穿过，避免读数文字和时间叠在一起
      Column()
        .width('100%')
        .height(38)
        .backgroundColor(C_BG)
        .position({ x: 0, y: 0 })
        .zIndex(10)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(C_BG)
  }
}