# HarmonyOS 7 三方库鸿蒙化手记：JsonER（JSON 急诊室）

把 npm 库 `jsonrepair@3.15.0` 移植进 HarmonyOS 7 本地 HAR 模块 `textkit`，再用 ArkUI 做成一间可以观察修复过程的“JSON 急诊室”示例工程。

- 配套文章（文字版）：[article.md](./article.md)
- 知识点：三方库鸿蒙化、本地 HAR（Static Library）、ArkTS / Stage 模型、`jsonrepair` 移植、`JSON.parse` 复核、hilog 观测
- 开发环境：DevEco Studio + HarmonyOS SDK API 20（compatibleSdkVersion / targetSdkVersion 均为 `6.0.0(20)`）
- 应用信息：bundleName `com.example.jsoner`，模块 `entry`，应用名“JSON 急诊室”，入口 `EntryAbility`
- 上游库：`jsonrepair@3.15.0`，ISC License，Copyright (c) 2020-2026 by Jos de Jong，<https://github.com/josdejong/jsonrepair>
- 许可文件：[JsonER/THIRD_PARTY_NOTICES.md](./JsonER/THIRD_PARTY_NOTICES.md)

## 核心代码在哪儿

| 位置 | 说明 |
| --- | --- |
| `JsonER/textkit/Index.ets` | HAR 对外门面：只导出 `repairJson(text: string): string` 与 `JSONRepairError` |
| `JsonER/textkit/oh-package.json5` | HAR 元数据，`main` 指向 `Index.ets`，license 为 ISC |
| `JsonER/textkit/build-profile.json5` | `apiType: stageMode`，`resOptions.copyCodeResource.enable: false` |
| `JsonER/textkit/hvigorfile.ts` | 静态库构建插件 `harTasks` |
| `JsonER/textkit/src/main/module.json5` | 模块类型声明为 `har` |
| `JsonER/textkit/src/main/ets/vendor/regular/jsonrepair.ts` | 上游主文件（783 行），仅改导入后缀、加文件头与 `@ts-nocheck` |
| `JsonER/textkit/src/main/ets/vendor/utils/stringUtils.ts` | 上游工具函数（251 行） |
| `JsonER/textkit/src/main/ets/vendor/utils/JSONRepairError.ts` | 上游错误类（9 行），带 `position` 字段 |
| `JsonER/textkit/src/main/ets/vendor/LICENSE-jsonrepair.md` | 上游 ISC 许可证原文 |
| `JsonER/entry/src/main/ets/pages/Index.ets` | 页面：样本切换、修复输出、VITALS、PATCH、HAR 病历、五条回归 |
| `JsonER/entry/src/main/ets/entryability/EntryAbility.ets` | 固定深色模式、全屏布局与状态栏文字颜色 |
| `JsonER/build-profile.json5` | 根工程 `modules` 同时登记 `entry` 与 `textkit` |
| `JsonER/entry/oh-package.json5` | `entry` 通过 `"textkit": "file:../textkit"` 引用本地 HAR |
| `screenshots/` | 四张带 Mate 70 Pro 模拟器边框的运行截图（图 1 至图 4） |

## 五个回归样本与实测输出

| 编号 | 症状 | 输入长度 | 输出长度 | 修复后的内容 |
| --- | --- | --- | --- | --- |
| 01 | 缺引号 + Python 常量 | 51 | 59 | `{"name": "Json ER", "level": 3, "open": true, "note": null}` |
| 02 | 数组和对象各多一个尾逗号 | 52 | 50 | `{"beds": 12, "waiting": [3, 2], "triage": "green"}` |
| 03 | 带 `//` 行注释和尾逗号 | 62 | 52 | 带换行空白的 `{"id": "ER-09", "tags": ["json", "repair"]}` |
| 04 | 截断的半截数组 | 69 | 71 | `{"patient": {"name": "Lin", "age": 27}, "symptoms": ["fever", "cough"]}` |
| 05 | 两段 JSON 粘在一起 | 17 | 22 | `[\n{"a": 1},\n{"b": 2}\n]` |

五条都用 `JSON.parse` 复核过，页面底部回归表全部显示“通过”。

## 实测读数与说明

在 Mate 70 Pro x86_64 模拟器（API 20）上启动页面时，对第一个 51 字符样本连续调用 `repairJson` 1000 次，取总耗时除以 1000 作为单次均值：

- 最新一轮：`total=186ms avg=0.186ms sink=59000`
- 之前几次冷启动：`total=421ms avg=0.421ms`、`total=235ms avg=0.235ms`、`total=173ms avg=0.173ms`

这不是严谨 benchmark：没有单独预热，`Date.now()` 只有毫秒分辨率，模拟器与真机性能不同，样例也只有 51 个字符。这些读数只说明该样例在这一台模拟器上的平均修复开销在亚毫秒级。

## 构建与运行（命令行）

```powershell
$env:DEVECO_SDK_HOME = "D:\Program Files\Huawei\DevEco Studio\sdk"
$env:NODE_HOME = "D:\Program Files\nodejs"
$env:JAVA_HOME = "D:\Program Files\Huawei\DevEco Studio\jbr"
$env:Path = "$env:NODE_HOME;$env:JAVA_HOME\bin;$env:Path"

# 在 JsonER 目录下安装本地依赖并构建
Set-Location JsonER
& "D:\Program Files\Huawei\DevEco Studio\tools\ohpm\bin\ohpm.bat" install
& "D:\Program Files\Huawei\DevEco Studio\tools\hvigor\bin\hvigorw.bat" assembleHap --no-daemon

# 安装到模拟器（hdc 设备地址以 hdc list targets 为准）
$hdc = "D:\Program Files\Huawei\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe"
& $hdc -t 127.0.0.1:5555 install -r "entry\build\default\outputs\default\entry-default-unsigned.hap"
& $hdc -t 127.0.0.1:5555 shell aa start -b com.example.jsoner -a EntryAbility

# 查看修复日志
& $hdc -t 127.0.0.1:5555 shell "hilog -x | grep JsonER | tail -n 20"
```

## 移植说明与已知限制

- 四张带模拟器边框的模拟器运行截图放在 `screenshots/` 目录，文字版文章见 [article.md](./article.md)；
- `jsonrepair` 三个文件移植进 HAR 时，只去掉了相对导入的 `.js` 后缀、删除了 `sourceMappingURL`、加上了来源注释与 `// @ts-nocheck`，算法实现未改动；
- `// @ts-nocheck` 是迁移妥协：上游是 JavaScript 写法，内部没有完整 ArkTS 类型检查，类型边界收在 `textkit/Index.ets` 的公共函数上；
- 页面里目前只有五条人工可见的回归样本，没有写 ohosTest 自动断言；
- 修复是同步调用，且没有输入长度上限，大文本或不可信输入在正式产品中应加长度保护并考虑移到 `TaskPool` / Worker；
- `jsonrepair` 是宽容修复器，不是校验器或安全解析器；修复结果在页面中还会再经过一次 `JSON.parse` 复核，不能直接当作可信业务数据使用。
