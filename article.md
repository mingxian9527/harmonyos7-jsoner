【共创稿事节】HarmonyOS 7 三方库鸿蒙化手记：把 jsonrepair 搬进 HAR，开了一间 JSON 急诊室

> 说明：文中图 1 至图 4 为 Mate 70 Pro 模拟器运行截图（画面均含模拟器窗口边框），原图放在本仓库 `screenshots/` 目录。

## 先看四张运行图


**图 1：首屏，原始标本是 `{name: 'Json ER', level: 3, open: True, note: None}`，右侧徽章变成 VALID JSON。**


**图 2：往下滑，修复输出、四张监护读数卡片，以及 BEFORE/AFTER 的第一处修补切片。**


**图 3：页面底部，画了 entry → textkit → jsonrepair 的调用关系，下面五条样本全部显示“通过”。**


**图 4：切到“行注释”标本后的界面，`// 夜间急诊记录` 和尾逗号都被处理掉了。**

这四张图都来自 Mate 70 Pro 模拟器（API 20）里的实际运行，不是设计稿。应用的 bundleName 是 `com.example.jsoner`，名字叫“JSON 急诊室”，但里面最核心的东西不是页面，而是一个叫 `textkit` 的本地 HAR。它把 npm 上的 `jsonrepair@3.15.0` 搬进了 HarmonyOS 7 工程，外面套一层很薄的 ArkTS 接口，再把修复过程做成监护读数、第一处修补切片和五条回归样本，摆在同一块屏幕上。

先说清楚它解决的是什么问题。接口返回的 JSON 少了一个引号，日志里的配置多了个尾逗号，从文档里复制出来的片段带着 `//` 注释，或者传输被截断，括号没来得及闭合——这些数据用 `JSON.parse` 直接解析会立刻抛异常。业务代码当然可以自己写几个 `replace` 兜底，但真实输入一多，正则就会开始互相打架：该补的引号补错位置，不该删的逗号被删掉，最后得到一段看似能解析、实际字段已经变形的东西。`jsonrepair` 的思路是逐字符扫描、按上下文补全，把“修坏 JSON”这件事变成一个确定的函数调用。我做的事，是把这么个纯函数库塞进 HAR，看看三方库鸿蒙化在工程层面到底要经过哪些关节。

## 一、先拆包，再决定怎么搬

拿到一个 npm 包，我一般不会直接复制粘贴进 `ets` 目录，而是先看三件事：包有多大、依赖有多深、有没有碰 Node 或浏览器专有 API。`jsonrepair@3.15.0` 的 `package.json` 很适合做迁移练习，里面根本没有 `dependencies` 字段，实际运行时依赖为零，许可证是 ISC，ESM 入口在 `lib/esm/index.js`，真正的核心逻辑集中在三个文件里：

```text
lib/esm/regular/jsonrepair.js   783 行
lib/esm/utils/stringUtils.js    251 行
lib/esm/utils/JSONRepairError.js  9 行
```

没有原生 `.node` 模块，没有 `node:fs`、`Buffer`、`process` 或者 `require` 这类运行时依赖，也没有异步 I/O。换句话说，它是一段输入字符串、输出字符串的纯函数代码，这正是最适合直接搬进 ArkTS 的类型。要提醒一点：文件行数是我把源码放进 HAR 后数的，包含注释和空行；这里说的“零依赖”只针对 `jsonrepair@3.15.0` 这个版本，不代表以后升级也一定如此，所以版本号要写死。

主文件里做的判断比想象中细。它不只是给键名补双引号，还处理单引号字符串、未加引号的 key、Python 风格的 `True`、`False`、`None`、尾随逗号、`//` 和 `/* */` 注释、被截断的数组或对象、Markdown 代码块围栏，以及两段粘贴在一起的 JSON。源码里的 `parseMarkdownCodeBlock` 会吃掉开头和结尾的 ```，输出阶段遇到换行分隔的多个根对象时会转成数组。我们的五个样本只覆盖了其中一小部分，文章后面会把每个样本的实际输出列出来。

同时也要认清它的边界：`jsonrepair` 是“宽容修复器”，不是“校验器”，更不是安全解析器。它会猜测你的意图，比如把 `True` 变成 `true`、把单引号变成双引号、给半截数组补上 `]}`。这些猜测在清理日志、修复配置时很实用，但在鉴权、金额结算这类场景里不能拿它替代严格校验。所以页面里每次修复之后都再调用一次 `JSON.parse`，只有这一步通过了才亮 VALID JSON 徽章。修得能读，和修得符合业务语义，是两件事。

### 它内部其实是一个逐字符扫描器

把 `regular/jsonrepair.ts` 打开从头读一遍，会发现它并不依赖什么复杂的语法树或解析器生成器，核心就是一个带下标的循环。`jsonrepair(text)` 定义了一个游标 `i` 和一段不断累加的 `output`，先调用 `parseMarkdownCodeBlock` 处理可能存在的 Markdown 围栏，再进入 `parseValue()` 解析根值；解析过程中会反复用到 `parseCharacter`、`parseWhitespaceAndSkipComments`、`parseString`、`parseObject`、`parseArray`、`parseNumber` 这些内部函数。遇到字符串时，它会同时兼容单引号和双引号，并在输出阶段把内容重新转义成合法的双引号字符串；遇到对象键名没有加引号时，它会先读出到冒号之前的 token，再补上一对双引号；遇到 `True`、`False`、`None` 这类 Python 写法时，则映射成 `true`、`false`、`null`，没有加引号的 `undefined` 也会被输出成 `null`。空白和注释在值之间会被跳过，所以 `//` 行注释和 `/* */` 块注释不会进入最终输出。

根值解析完以后，它还会继续看后面有没有逗号或新的值。如果输出以逗号或换行结尾，而后面又出现了一个值的开头，它就把这些内容当成“换行分隔的多段 JSON”，在最外层补上一对中括号，统一变成数组。这也是第五条样本 `{"a": 1}\n{"b": 2}` 会变成 `[\n{"a": 1},\n{"b": 2}\n]` 的原因。反过来，如果扫描到一半遇到无法识别的字符，或者输入在值还没读完时就结束，源码会调用 `throwUnexpectedEnd`、`throwUnexpectedCharacter` 之类的函数，抛出带 `position` 的 `JSONRepairError`。

理解这一点之后，就能明白它为什么既好用又需要复核：整个修复过程依赖的是“看到什么符号就猜什么意图”的状态判断，而不是先校验一份严格的 JSON Schema。它不知道 `level` 应该是数字还是字符串，也不知道 `note` 缺失时该不该补 `null`，只是尽量让文本能通过语法解析。纯函数、没有共享状态、没有异步回调，这些特点让它能安全地被页面连续调用一千次；但“猜得合理”不代表“猜得正确”，页面上的 `JSON.parse` 复核和原样展示输出，就是为了让人能亲眼看到它到底改成了什么。

## 二、建一个能被 entry 引用的本地 HAR

HarmonyOS 7 的 Stage 模型工程里，HAR 是静态共享包，适合把可复用的纯逻辑和资源单独拆出去。DevEco Studio 新建 Static Library 模块之后，目录骨架是这样：

```text
JsonER/
├── AppScope/
├── build-profile.json5
├── entry/
│   ├── oh-package.json5
│   └── src/main/ets/pages/Index.ets
├── textkit/
│   ├── hvigorfile.ts
│   ├── build-profile.json5
│   ├── oh-package.json5
│   ├── Index.ets
│   └── src/main/
│       ├── module.json5
│       └── ets/vendor/
│           ├── LICENSE-jsonrepair.md
│           ├── regular/jsonrepair.ts
│           └── utils/
│               ├── JSONRepairError.ts
│               └── stringUtils.ts
└── THIRD_PARTY_NOTICES.md
```

要让 `entry` 能 `import { repairJson } from 'textkit'`，至少要把四条关系接上，缺一条编译或运行就会出问题。

第一条，根目录的 `build-profile.json5` 在 `modules` 数组里登记 `textkit`。DevEco Studio 建模块时通常会自动加，但命令行手写工程时很容易漏：

```json5
"modules": [
  {
    "name": "entry",
    "srcPath": "./entry",
    "targets": [
      {
        "name": "default",
        "applyToProducts": ["default"]
      }
    ]
  },
  {
    "name": "textkit",
    "srcPath": "./textkit"
  }
]
```

第二条，`textkit/oh-package.json5` 里模块名和入口要对得上，依赖写成空对象，许可证写 ISC，和上游保持一致：

```json5
{
  "name": "textkit",
  "version": "1.0.0",
  "description": "jsonrepair 3.15.0 的 HarmonyOS HAR 封装，供 JSON 急诊室示例使用",
  "main": "Index.ets",
  "author": "mingxian9527",
  "license": "ISC",
  "dependencies": {}
}
```

第三条，`textkit/src/main/module.json5` 声明自己是一块 HAR，而不是 entry 或 feature：

```json5
{
  "module": {
    "name": "textkit",
    "type": "har",
    "deviceTypes": ["phone"]
  }
}
```

第四条，`entry/oh-package.json5` 通过本地文件协议引用它：

```json5
"dependencies": {
  "textkit": "file:../textkit"
}
```

这里用的是 `file:../textkit`，不是脱敏后的版本号，也不是仓库地址。改动依赖以后先跑 `ohpm install`，让本地 `oh_modules` 里的链接刷新，再执行 `hvigorw assembleHap --no-daemon`。我的构建环境里要先把 `JAVA_HOME` 指向 DevEco Studio 自带的 `jbr`，把 `NODE_HOME` 和 `DEVECO_SDK_HOME` 指到对应目录，否则命令行可能报找不到 SDK 或 Node。`textkit/build-profile.json5` 里是标准 HAR 配置，`apiType` 为 `stageMode`，`copyCodeResource.enable` 为 `false`，`hvigorfile.ts` 使用 `harTasks`，这些保持模板生成的内容即可。应用侧的 `build-profile.json5` 把 `compatibleSdkVersion` 和 `targetSdkVersion` 都设为 `6.0.0(20)`，模拟器对应的就是 API 20。

这块 HAR 目前没有 UI 资源、没有 rawfile、没有权限声明，所以配置比较轻。如果后续要做多设备，`deviceTypes` 得按实际支持范围补齐；但现在这个示例就是手机竖屏模拟器，先保持最小配置，减少不必要变量。

## 三、移植时真正动刀的地方只有三处

上游代码从 `lib/esm` 复制到 `textkit/src/main/ets/vendor` 之后，文件名从 `.js` 改成 `.ts`，算法一行没重写。真正改动的地方，说起来只有三处加一个许可证文件。

第一处是导入路径。上游 ESM 源码里的相对导入带着 `.js` 后缀，例如：

```js
import { JSONRepairError } from '../utils/JSONRepairError.js';
import { endsWithCommaOrNewline /* ... */ } from '../utils/stringUtils.js';
```

ArkTS / Hvigor 在解析相对模块时按 `.ets`、`.ts` 去找，`:port` 后缀的 `.js` 写在这里会导致模块解析失败。我把两处 `.js` 去掉了，变成：

```ts
import { JSONRepairError } from '../utils/JSONRepairError';
import { endsWithCommaOrNewline /* ... */ } from '../utils/stringUtils';
```

同时把文件末尾给调试工具看的 `//# sourceMappingURL=...` 删掉，避免构建器或设备日志里出现一条指向不存在 `.map` 文件的路径。

第二处是每个移植文件开头的两行声明：

```ts
// @ts-nocheck
// Ported from jsonrepair 3.15.0 (ISC License, Copyright (c) 2020-2026 by Jos de Jong). See THIRD_PARTY_NOTICES.md.
```

这里得诚实交代：`@ts-nocheck` 是妥协。上游代码原本是 JavaScript 写法，变量默认是隐式类型，有些函数参数和返回值在 ArkTS 严格检查下会报出一长串类型错误。如果要把这 1043 行全部补成严格类型，工作量不小，而且一旦上游发新版，升级时还要重新对一遍。我的选择是保留上游内部实现不动，把类型边界收在 HAR 的公共入口上：应用侧只能看到 `repairJson(text: string): string` 和 `JSONRepairError`，拿不到内部那些松散类型。代价是 HAR 内部没有静态类型保护，回归完全依赖后面的五条样本和后续测试；如果是长期维护的项目，建议逐步把关键函数补上类型，或者至少把 `@ts-nocheck` 限定在 `vendor` 目录并且写进维护文档。至少要让编译器和 IDE 打开这个文件时，任何人第一眼就知道这里为什么没类型检查。

第三处是 HAR 的公共门面 `textkit/Index.ets`。它短到只有七行，但决定了这个三方库在鸿蒙工程里以什么姿态出现：

```ts
import { jsonrepair } from './src/main/ets/vendor/regular/jsonrepair';
import { JSONRepairError } from './src/main/ets/vendor/utils/JSONRepairError';

export { JSONRepairError };

export function repairJson(text: string): string {
  return jsonrepair(text) as string;
}
```

这里的 `as string` 不是装饰。上游 `jsonrepair(text)` 的返回值在 TypeScript 里被推断为 `any` 或联合类型，应用侧不应该拿到一个 `any` 再自己猜；用门面函数把入参和返回值都钉成 `string`，页面里就能放心地调用 `.length`、做字符串比较，也能让 `JSON.parse` 的入参类型变成明确的 `string`。`JSONRepairError` 一并导出，是因为上游遇到无法修复的输入时会抛出这个错误，错误信息里带 `position`，调用方想知道问题出在第几个字符时能拿到。页面目前只在 catch 里读取 `err.message`，没有按字符位置标红输入，这也是后面可以补的方向。

第四处其实是许可合规：把上游的 `LICENSE.md` 复制成 `textkit/src/main/ets/vendor/LICENSE-jsonrepair.md`，再在工程根目录放一份 `THIRD_PARTY_NOTICES.md`，写清上游仓库地址、版本、三个移植文件和 ISC 许可证全文。代码文件头的注释也指向这个 NOTICE。三方库鸿蒙化不只是让它能编译，版权声明和许可证随包分发同样得保留；HAR 打包以后如果要把模块单独发给别人，这份 NOTICE 最好一起带出去。

## 四、页面：把修复过程摊开给人看

页面我没有做成“一个输入框加一个输出框”的极简工具。原因很简单：如果只显示最终结果，我无法判断那段合法 JSON 是不是被修得对，更看不到它花了多久、第一处改在哪个字符。既然这是一个用来观察三方库行为的示例工程，页面就该像监护仪一样把中间量露出来。

界面用的是深色底，背景 `#07141C`，面板 `#0E222B`，分割线 `#1E3D47`，正文 `#E8F4F0`，薄荷绿 `#4FE0B5` 表示通过和主操作，琥珀色 `#FFC857` 表示修补点，珊瑚红 `#FF7A6B` 表示错误，天蓝 `#5BC8FF` 用于字符变化。整页从上到下是：

1. 顶栏：一个 ER 方形标记、“JSON 急诊室”标题、`TRIAGE 09 / JSONREPAIR 3.15.0` 副标题，右侧 ON-DEVICE 胶囊；
2. 标题区：“把一段坏掉的 JSON，抬进抢救室”和一段说明；
3. 样本库：五个横向排列的 chips，点一下换一份标本；
4. 输入卡片：`01 / 原始标本`，显示字符数，`TextArea` 高度 154，下面提示当前标本类型；
5. 主按钮：`开始抢救`，点击重新执行修复；
6. 输出卡片：`02 / 修复输出`，右上角显示 VALID JSON / CHECK FAILED / NO RESULT；
7. 监护读数 VITALS：四张卡片，分别是单次修复耗时、字符变化、首个修补点、JSON 校验；
8. 第一处修补 PATCH：BEFORE 和 AFTER 两段代码切片；
9. HAR 病历 CHART：entry → textkit → jsonrepair 三个节点，以及包名、上游版本、移植方式；
10. 样本回归：五条病例的颜色、长度变化和“通过/失败”；
11. 页脚：版本、许可证和模拟器信息。

整页只用了 ArkUI 自带的基础组件，没有引第三方 UI 库，也没有放图片资源，配色和字号全部收在文件顶部的几个颜色常量里。这样做的好处是示例工程足够轻，构建时不用额外解析资源依赖，别人把 `Index.ets` 拷走也能直接看明白每一块布局怎么来的；代价是如果要适配更小的屏幕或者横屏，像五张 VITALS 卡片两列排布、底部回归表固定列宽这些地方还得再调。当前设计尺度是按 1316 像素宽的模拟器截图来的，字比较小，但信息密度够高，一屏能同时看到输入、输出和读数。

HAR 病历区那三个节点和下面的三行说明，我原本可以省掉，但最后还是留下了。它把“页面调用 `repairJson`，`repairJson` 来自 `textkit`，`textkit` 封装的是 `jsonrepair 3.15.0`”这条链路直接画在界面上：以后如果页面结果不对，先看是不是 entry 调错了门面，再看 HAR 里的版本是不是升级过，最后才去怀疑上游算法；如果换一个人接手，这三行信息也省得他翻半天配置文件。对示例项目来说，让结构可见比让界面更花哨更有用。

页面里的 `VitalCard`、`PipeNode`、`CaseRow` 都是拆出来的 `@Component`，用 `@Prop` 接收值，这样布局读起来不会变成一坨重复样式。真正的逻辑集中在几个 `@State` 和四个方法里：

```ts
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
```

`aboutToAppear()` 里做三件事：把第一个样本装进输入框并调用 `runRepair()`，调用 `runBenchmark()` 跑一千次取平均，再调用 `runCaseBoard()` 生成五条回归结果。这样应用一启动，首屏就是一张有读数的“病历”，不用等用户先点按钮。

`runRepair()` 是整个页面的核心。它先挡住空输入，再计时调用 `repairJson`，随后用 `JSON.parse` 复核，计算字符增减和第一处修补位置，最后把一行日志打到 hilog：

```ts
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
  this.errorText = err instanceof Error ? ('抢救失败：' + err.message) : '抢救失败：上游抛出了无法识别的异常。';
}
```

这段日志的格式值得保留。`in=51 out=59 delta=8 valid=true cost=1ms` 一行就能看出输入长度、输出长度、净变化、是否通过复核和耗时，排查问题时不用把页面翻来翻去。`hilog` 的格式化参数分别用 `%{public}d`、`%{public}s`，`DOMAIN` 设为 `0x0000`，`TAG` 是 `JsonER`，在终端里执行 `hdc shell "hilog -x | grep JsonER | tail -n 20"` 就能捞出来。需要注意 `Date.now()` 在设备上的分辨率是毫秒级，修复 51 个字符经常显示 `cost=0ms` 或 `cost=1ms`，这个数只能说明“这一下没卡住”，不能当成精确耗时，后面会专门讲。

`updatePatchInfo()` 是我自己加的一个小工具，用来回答“到底改了哪儿”。它从两个字符串的开头逐个字符比较，找到第一个不同的下标 `pos`，再扫一遍 `before` 中 `pos` 之前的换行符，把下标换算成行列号，最后各取 `pos - 12` 到 `pos + 26` 个字符作为前后切片，换行替换成 `↵` 显示。第一个样本的原文开头是 `{name:`，修复结果开头是 `{"name"`，前两个字符 `{` 和 `n` 相同，第三个字符 `a` 对 `"`，所以首个修补点落在第 1 行第 2 列，截图里显示 L1:C2。这个位置不是上游告诉我的，而是页面自己比对出来的；上游的 `JSONRepairError` 只在失败时给 position，成功修复时不会返回一份 diff，所以我用最简单的前缀比对补上了这个信息。

样本切换这里踩过一个小坑，值得写出来。五个样本用 `ForEach` 渲染成可点击的 `Text`，点击时执行 `loadPreset(index)`，它会同时改 `activePreset` 和 `inputText`：

```ts
private loadPreset(index: number): void {
  this.activePreset = index;
  this.inputText = this.presets[index].text;
  this.runRepair();
}
```

问题是 `TextArea` 绑定了 `onChange`，程序化修改 `inputText` 之后，输入框内容变化也可能触发回调；如果回调里无条件执行 `this.activePreset = -1`，页面刚点完“行注释”就会马上显示“手工编辑，未选样本”，绿色高亮也会消失。我第一版就是这样，切样本后提示文案错乱。改法是把 `onChange` 里拿到的 `value` 和当前选中样本的原文比一下：

```ts
.onChange((value: string) => {
  this.inputText = value;
  if (this.activePreset >= 0 && value !== this.presets[this.activePreset].text) {
    this.activePreset = -1;
  }
})
```

只有内容真的和选中的样本不同，才认为用户开始手工编辑、取消选中；如果只是加载样本触发的同值回调，就保持高亮。图 4 里点击“行注释”后绿色背景还在，标题也正确显示“当前标本：带 // 注释的夜间记录”，说明这个判断生效了。

还有一个纯视觉问题：为了把深色背景铺到状态栏下面，`EntryAbility` 里调用了 `setWindowLayoutFullScreen(true)`，把状态栏颜色设成全透明、文字设成浅色 `#EAF4F2`。这在首屏很漂亮，但页面往下滚时，正文会直接从状态栏的时间和信号图标后面穿过，截图里“11:35”和 `BEFORE` 文字叠在一起，很难看。最后我在 `Stack` 最上层加了一条 38vp 高、背景色等于页面底色的固定 `Column`，`zIndex(10)`，相当于给状态栏垫了一块不透明的底。滚动内容从它下面经过时被盖住，首屏因为正文顶部留了 54vp 内边距，不受影响。图 2 和图 3 的顶部现在只有干净的状态栏，没有文字打架，就是这条遮罩的功劳。

`EntryAbility` 本身没有太多逻辑，但几件事最好一开始就定好。`onCreate` 里通过 `setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_DARK)` 把应用固定为深色模式，避免系统跟随浅色主题时页面文字和背景对比度变化；`onWindowStageCreate` 里先 `loadContent('pages/Index')`，再取主窗口设置沉浸式布局和状态栏文字颜色。这两个窗口设置调用失败时都会走 `catch` 打错误日志，不会让应用崩掉；这样即使某台设备的窗口实现有差异，页面仍然能正常显示，只是状态栏背景可能恢复成系统默认。全屏布局带来的收益是深色页面可以一直延伸到屏幕最上沿，代价就是刚才说的滚动内容穿透状态栏，所以遮罩那一步不能省。

页面还要处理两种失败情况。第一种是输入为空：点“开始抢救”时如果去掉首尾空白后长度为 0，`runRepair()` 会直接返回，把 `hasResult` 和 `validJson` 置为 `false`，清空输出，并写入错误文案“标本为空：先往输入框里放一段 JSON。”。这时输出卡片的徽章变成 NO RESULT，边框变为珊瑚红，下面不会残留上一次的结果，避免用户误以为空输入也能修复。第二种是上游抛异常：`repairJson` 调用失败后，页面把 `hasResult` 置为 `false`，显示“抢救失败：”加上异常的 `message`，并且通过 `hilog.error` 记下错误。还有一种情况是修复函数返回了字符串，但 `JSON.parse` 没通过，这时 `hasResult` 仍然是 `true`，只是 `validJson` 为 `false`，徽章显示 CHECK FAILED，错误文案写明“修复结果仍无法解析：”以及解析器给的报错信息。三种状态对应三套提示，互不混用。

手动编辑输入框时，`activePreset` 会被置成 `-1`，输入卡片底部的提示变成“手工编辑，未选样本”，五个样本 chips 全部恢复未选中样式；此时点“开始抢救”，走的是同一个 `runRepair()`，结果和 VITALS 会按当前文本重新计算。样本 chips 外面套了一层横向 `Scroll`，关闭了滚动条，当前五个两字或四字的标签在模拟器宽度下能完整排下，如果以后增加标签或换成小屏设备，横向滚动能兜底而不至于把布局挤坏。`TextArea` 固定了 154 的高度，输入很长时在框内滚动，不会把下面的按钮和输出卡片顶出屏幕；目前没有给输入加长度上限，这一点在前面已经说过，属于演示版和正式工具之间的差距。

## 五、五份标本，五条回归

页面里放了五个预设样本，不是随便选的，它们分别对应 `jsonrepair` 最常被提到的五类残缺。点样本 chips 会立刻重新修复；启动时 `runCaseBoard()` 又会把五条都跑一遍，把长度变化和结果填进底部回归表。下表里的输入、输出和长度是我在模拟器上跑出来的，同时也用 Node 版原库 `jsonrepair@3.15.0` 交叉核对过，两边结果一致。

| 编号 | 症状 | 输入长度 | 输出长度 | 修复后的内容 | 回归结果 |
| --- | --- | --- | --- | --- | --- |
| 01 | 缺引号 + Python 常量 | 51 | 59 | `{"name": "Json ER", "level": 3, "open": true, "note": null}` | 通过 |
| 02 | 数组和对象各多一个尾逗号 | 52 | 50 | `{"beds": 12, "waiting": [3, 2], "triage": "green"}` | 通过 |
| 03 | 带 `//` 行注释和尾逗号 | 62 | 52 | `{\n  \n  "id": "ER-09",\n  "tags": ["json", "repair"]\n}` | 通过 |
| 04 | 截断的半截数组 | 69 | 71 | `{"patient": {"name": "Lin", "age": 27}, "symptoms": ["fever", "cough"]}` | 通过 |
| 05 | 两段 JSON 粘在一起 | 17 | 22 | `[\n{"a": 1},\n{"b": 2}\n]` | 通过 |

第一条是典型的“手写配置”现场：键没有双引号，值用了单引号，布尔值和空值写成了 Python 的 `True`、`None`。修复后的字符串在 `Json ER` 和 `level` 之间补上了双引号，`True` 和 `None` 变成小写的 `true`、`null`，长度从 51 涨到 59。图 1 的输出卡片里能看到完整结果；图 2 的 PATCH 切片里，BEFORE 是 `{name: 'Json ER', level: 3,`，AFTER 是 `{"name": "Json ER", "level"`，第一处不同正好落在键名后面的引号上，所以标 L1:C2。

第二条是尾逗号。原文 `{"beds": 12, "waiting": [3, 2,], "triage": "green",}` 里，`2` 后面多一个逗号，`"green"` 后面也多一个。`jsonrepair` 把两个逗号都去掉，长度减少 2，变成 50，解析通过。这里不需要人工判断“哪个逗号是多余的”，扫描到数组或对象的闭合符之前会自动处理。

第三条模拟夜间记录，原文带一行中文注释 `// 夜间急诊记录`，`"repair"` 后面还有尾逗号。修复后注释被清掉，数组闭合，长度从 62 变成 52。注意输出的 `{` 后面留了两行空白，因为上游删掉注释内容时没有把这一行完全吃掉，这不影响合法性；如果业务要求输出紧凑格式，可以在门面外面再套一层 `JSON.stringify(JSON.parse(repaired))`，但这个格式化步骤不该塞进 `repairJson` 的职责里。图 4 就是切到这一条之后的界面，日志里对应 `repair in=62 out=52 delta=-10 valid=true cost=0ms`。

第四条是把半截传输的内容补齐。原文停在 `"cough"` 后面，没有 `]` 和 `}`；修复器补上右方括号和右花括号，长度从 69 变成 71，正好加两个字符。这里能看出宽容修复的价值，也能看出它的风险：如果真正被截断的是 `"cough"` 后面的下一项字段，补上 `]}` 只是让它“能解析”，丢掉的字段并不会凭空回来，所以业务上仍然要结合传输日志判断这份数据是否完整。

第五条是两段根对象贴在一起。原文 `{"a": 1}\n{"b": 2}` 用单个 `JSON.parse` 解析会报错，修复器把它包成一个数组，并在每段之间保留换行，得到 22 个字符的 `[\n{"a": 1},\n{"b": 2}\n]`。这个行为对日志流、批量导入很实用，但也要注意它的语义变化：从“两个独立文档”变成“一个两项数组”，调用方得知道自己拿到的是什么。

这五条全部通过了页面末尾的“HAR 调用 + JSON.parse 复核”。不过说句实话，五条样本只能算冒烟测试，不能替代单元测试。真要给这个 HAR 发版，应该把同样的样例搬到模块的测试目录里，用 ohosTest 或本地测试框架写成断言，再补充空字符串、超长输入、包含转义引号的字符串、深层嵌套、Markdown 代码块、连续多段 JSON、非法字符等场景。现在页面的回归表是“人工可见”，不是“自动可拦截”，这是这个示例项目离生产使用还差的一步。

## 六、0.186 ms 该怎样读

图 2 左上角那张“单次修复耗时”卡片显示 `0.186 ms`，下面小字是“1000 次总耗时 186 ms”，右上角还标了“1000 次调用均值”。这个数来自 `runBenchmark()`：

```ts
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
```

`sink += out.length` 是为了让每次修复结果都被实际使用，避免编译器或运行时把循环优化掉；样例每次输出 59 个字符，一千次累加正好是 59000，日志里的 `sink=59000` 能反过来证明循环确实跑完了 1000 次。但除此之外，这个测试很朴素，读它的时候至少要注意以下几点。

第一，它没有单独预热。`aboutToAppear()` 里先跑了一次 `runRepair()`，再跑 `runBenchmark()`，第一次调用已经承担了部分类加载和初始化，但 JIT 预热并不充分。不同次启动的数据会有波动：我前后几次安装运行看到的日志分别是 `total=421ms avg=0.421ms`、`total=235ms avg=0.235ms`、`total=173ms avg=0.173ms`，最新这一轮是 `total=186ms avg=0.186ms`。同一台模拟器、同一份代码，冷启动时能差出一倍多，所以 0.186 ms 只是这一次运行的观测值，不是这个库的性能标称值。

第二，`Date.now()` 只有毫秒分辨率，单次修复那行日志里的 `cost=0ms`、`cost=1ms`、`cost=2ms` 都只能当粗略参考。要测单次调用，应该用高精度计时器跑足够多轮再取均值，或者直接看一千次循环的总耗时。页面卡片写的是均值，不是单次实测，这个文案我特意写清楚了，免得看截图的人误解。

第三，模拟器是 x86_64 架构，Mate 70 Pro 真机是另一套硬件和运行时，这些数字不能直接搬过去做对比。更何况样例只有 51 个字符，换成几 KB 的日志或更大的配置，耗时曲线会怎么变，目前没有测。这里只是回答一个很具体的问题：在这个模拟器上，修一段 51 字符的坏 JSON，平均下来是亚毫秒级，页面启动时顺手跑一千次会占掉主线程大约两百毫秒。两百毫秒放在首屏加载阶段可以接受，但如果放到用户点按钮的交互路径上高频调用，就该考虑挪到 `TaskPool` 或 Worker 里，至少也别在 UI 线程一次跑一千轮。

## 七、三方库鸿蒙化，麻烦多半在代码之外

这次把 `jsonrepair` 接进 HarmonyOS 7，真正的算法移植几乎没花时间：三个文件复制过去，改导入后缀，加 `@ts-nocheck`，写一个七行门面，就能编译运行了。时间主要花在下面这些看起来和算法无关、但少一个都不行的地方。

第一是判断三方库的类别。同样是“鸿蒙化”，纯 TS/JS 函数库、带原生 `.so` 的库、依赖 Node 内置模块的库，难度完全不是一个量级。这次运气好，`jsonrepair` 没有依赖、没有 I/O、没有 Node 专有 API，所以可以直接在 HAR 里跑。如果遇到依赖 `fs`、`path`、`Buffer` 的包，就要先判断哪些能力在端侧真的用得上，再决定是替换成 `@ohos.file.fs` 等系统 Kit，还是只保留纯计算部分。带 C/C++ 符号的包则要走 CMake/NAPI 那一套，把 `.so` 按 ABI 打进 `libs`，再用 NAPI 暴露函数，和这次的做法不是同一条路。

第二是模块引用关系。HAR 不是复制文件夹就完了，根 `build-profile.json5` 的 `modules` 注册、`entry/oh-package.json5` 的 `file:../textkit`、`textkit` 自己的 `oh-package.json5` 和 `module.json5`、`hvigorfile.ts` 里的 `harTasks`，这些地方任何一个写错，构建就会在解析依赖或打包阶段报错。改完依赖后记得重新执行 `ohpm install`，不要只改 `package.json` 就编译。还有大小写问题：Windows 文件系统不区分大小写，`JSONRepairError.ts` 写成 `jsonrepairError.ts` 在本地可能能编过，推到 GitHub 的 Linux 环境或者换一台机器就可能找不到文件。这个项目里实际文件名是 `JSONRepairError.ts`，导入语句的大小写也保持一致，提交前值得核对一遍。

第三是类型边界。`@ts-nocheck` 能让迁移最快跑通，但它意味着 HAR 内部的类型错误不会被编译器拦下。比较稳妥的做法是把第三方代码集中放在 `vendor` 目录，禁止应用层直接导入内部文件，只允许从 `Index.ets` 门面导入；对外暴露的每个函数都写明确类型；版本号和上游 commit 或 tag 写进 NOTICE；每次升级上游都重新跑一遍回归样例。这个示例为了控制篇幅没有再写单元测试，真要做成可发布的包，测试和类型声明比页面重要。

第四是运行时保护。`jsonrepair` 会尽量把输入修成合法 JSON，但它的行为是启发式的：该补引号的地方补引号，该补括号的地方补括号，遇到无法处理的输入就抛 `JSONRepairError` 并带位置。调用方需要给输入长度设上限，捕获异常并把失败显示给用户，修复成功后仍然用 `JSON.parse` 复核；不要把修复结果直接当成可信数据写进数据库或者用于权限判断。页面里 `runRepair()` 之所以套了两层 try-catch，一层包修复、一层包 `JSON.parse`，就是为了把“修复失败”和“修完仍然解析失败”区分开；虽然后者在这个库里很少见，但真出现时应该让用户看到错误，而不是继续显示一个看似正常的输出。

第五是性能路径。HAR 里的 `repairJson` 是同步函数，调用一次就跑一次。短文本没问题，大文本会把 UI 线程占住；更麻烦的是，如果输入来自不受信任的外部接口，还要考虑长度上限和异常输入导致的扫描开销。这个示例的页面把输入框高度限制在 154，没有做长度限制，也没有把修复放进 Worker，是因为样本都在 70 个字符以内，演示够用。真要上线，至少要在按钮点击前判断长度，超过阈值时提示换用后台任务；如果并发调用多，还可以把修复放进 `TaskPool`，把结果通过消息回传。这里没有现成实现，只能算留给下一次的待办。

把这套做法收拢一下，可以变成一张以后迁别的库时也能照着走的核对表：

| 核对项 | 这次对 `jsonrepair` 的做法 | 如果要长期维护，还可以补什么 |
| --- | --- | --- |
| 依赖闭包 | 确认 `dependencies` 为空，只有三个源文件 | 升级前重新检查依赖树，出现传递依赖时先补包 |
| Node / 宿主 API | 全文检索 `process`、`Buffer`、`require` 等，没有命中 | 把检索脚本放进升级流程，避免新版引入 Node 调用 |
| 模块接线 | 根 `build-profile` 登记、`entry` 用 `file:` 引用、`ohpm install` 后构建 | 把命令写进 README，减少换机器时的重复排查 |
| 类型边界 | 应用层只从 `Index.ets` 引入，内部文件加 `@ts-nocheck` | 分阶段给核心函数补类型，或维护一份类型声明 |
| 行为验证 | 五个样本加 `JSON.parse` 复核，页面底部展示回归表 | 改成 ohosTest 里的自动断言，覆盖空串、超长文本、嵌套和异常输入 |
| 性能与线程 | 启动时一千次循环取均值，记录多次冷启动波动 | 用高精度计时，补大文本数据，把重活移到 `TaskPool` |
| 许可合规 | 保留 `LICENSE-jsonrepair.md`、根目录 NOTICE、文件头署名 | 单独发布 HAR 时把 NOTICE 一并打进产物说明 |

版本升级这件事也值得提前想好。现在 HAR 里写死了 `3.15.0`，源码头注释和 NOTICE 都标了同一个版本号。如果上游以后发布 `3.16` 或者 `4.x`，比较稳妥的流程是：先在独立分支把新版 `lib/esm` 的三个文件重新复制进 `vendor`，按同样三处改动处理导入、文件头和门面，再用本地 Node 脚本把五个样本的输出和长度逐一对比；有差异就回到页面里确认是修复策略变化还是 bug，没有差异再跑页面和回归表。如果新版新增了依赖或用了新的 Node API，就得先停下来评估，而不是抱着“能编译就行”的心态直接覆盖。这样做麻烦一点，但比在业务出问题时才发现上游行为变了要好得多。

## 八、想自己跑一遍的话

工程目前在 `JsonER` 目录，核心文件就这些：

```text
JsonER/
├── build-profile.json5                 根工程，modules 里登记 entry 和 textkit
├── THIRD_PARTY_NOTICES.md              上游许可证与文件说明
├── entry/
│   ├── oh-package.json5                依赖 "textkit": "file:../textkit"
│   └── src/main/ets/
│       ├── entryability/EntryAbility.ets  深色模式、全屏状态栏配置
│       └── pages/Index.ets             急诊室页面与交互逻辑
└── textkit/
    ├── Index.ets                       对外只暴露 repairJson 与 JSONRepairError
    ├── oh-package.json5                HAR 元数据，license 为 ISC
    ├── build-profile.json5
    ├── hvigorfile.ts
    └── src/main/
        ├── module.json5                type 为 har
        └── ets/vendor/
            ├── regular/jsonrepair.ts
            ├── utils/stringUtils.ts
            ├── utils/JSONRepairError.ts
            └── LICENSE-jsonrepair.md
```

复现步骤按我实际操作顺序列一下：

1. 在 DevEco Studio 新建 HarmonyOS Stage 工程，设备类型选 phone，SDK 选 API 20；或者用命令行建好 entry 工程后在根 `build-profile.json5` 的 `modules` 里加 `textkit`。
2. 新建 Static Library 模块，名字必须是 `textkit`，模块类型 HAR，和 `textkit/src/main/module.json5` 里的 `name`、`type` 保持一致。
3. 从 `jsonrepair@3.15.0` 的 `lib/esm` 复制 `regular/jsonrepair.js` 和 `utils/` 下两个文件到 `textkit/src/main/ets/vendor`，文件后缀改 `.ts`，去掉相对导入的 `.js` 后缀和 `sourceMappingURL`，顶部加 `@ts-nocheck` 和来源注释。
4. 把上游 `LICENSE.md` 复制为 `vendor/LICENSE-jsonrepair.md`，根目录补 `THIRD_PARTY_NOTICES.md`；写 `textkit/Index.ets` 门面。
5. 在 `entry/oh-package.json5` 里加 `"textkit": "file:../textkit"`，回到工程根目录执行 `ohpm install`，再执行 `hvigorw assembleHap --no-daemon`，看到构建成功并产出 `entry/build/default/outputs/default/entry-default-unsigned.hap`。
6. 启动模拟器，确认 `hdc list targets` 能看到设备，执行 `hdc install -r <hap 路径>`，再执行 `hdc shell aa start -b com.example.jsoner -a EntryAbility`，页面启动后就能看到首屏的缺引号修复结果。
7. 点“尾逗号”“行注释”“半截数组”“多段 JSON”切换样本，或者手动改输入框再点“开始抢救”；用 `hdc shell "hilog -x | grep JsonER | tail -n 20"` 看每次修复的长度和校验日志，和页面上的 VITALS、PATCH、回归表对照。

源码已经整理在 [harmonyos7-jsoner](https://github.com/mingxian9527/harmonyos7-jsoner) 仓库里，`textkit` 和 `entry` 都是完整可编译的目录，文章里用到的四张带模拟器边框的截图也放在 `screenshots` 目录。文章末尾不放参考链接列表了，上游库的地址、版本和 ISC 许可证全文都写在 `THIRD_PARTY_NOTICES.md` 和代码文件头里；真要找上游，搜索 `josdejong/jsonrepair` 就能找到。

把这段代码收尾的时候，模拟器上还停在“行注释”那条样本上，状态栏显示 11:39，`textkit` 里的三个 `.ts` 文件加起来 1043 行。搬过来的代码几乎原封不动，真正花时间的是模块怎么被 entry 找到、类型边界收在哪儿、修复后怎么复核、性能数字该怎么解释。下次再碰到坏掉的接口返回，我大概还是会先把它丢进这间小小的 JSON 急诊室，看一眼 L1:C2 到底改在了哪里，再决定要不要相信这份数据。

