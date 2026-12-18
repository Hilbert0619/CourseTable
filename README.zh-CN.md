# CourseTable · 课程表

[English](README.md) | **简体中文**

一款原生 iOS 课表与学习计划应用，附带考研英语背单词功能：**Swift + SwiftUI + SwiftData + WidgetKit**，iOS 17+，界面支持英文和简体中文。课表、待办和专注记录都保存在手机上，不需要账户。登录**单词**页使用的账户后，它们还可以通过 Supabase 同步（**云同步**）；Muse 这类个人 AI 助手也能凭令牌通过 API 读取这些数据，并在你允许的范围内添加和修改待办、课程和考试（**AI 助手访问**），它的每次改动你都能撤销。当前版本：**0.8.1**（build 15）。

[![CourseKit](https://github.com/Hilbert0619/CourseTable/actions/workflows/coursekit.yml/badge.svg)](https://github.com/Hilbert0619/CourseTable/actions/workflows/coursekit.yml)
[![iOS](https://github.com/Hilbert0619/CourseTable/actions/workflows/ios.yml/badge.svg)](https://github.com/Hilbert0619/CourseTable/actions/workflows/ios.yml)
[![Backend](https://github.com/Hilbert0619/CourseTable/actions/workflows/backend.yml/badge.svg)](https://github.com/Hilbert0619/CourseTable/actions/workflows/backend.yml)

标签页：**今天**、**课表**、**专注**、**单词**、**设置**。开发记录：[v0.1（课表）](docs/v1-development-record.md) · [v0.2（单词）](docs/v2-development-record.md)。规格说明：[背单词](docs/vocabulary-spec.md) · [待办、专注计时与上课提醒](docs/todos-focus-spec.md) · [AI 帮助](docs/ai-spec.md) · [AI 助手](docs/ai-agent-spec.md)。设计说明：[0.6–0.7（外观、考试、高亮）](docs/design-0.7.md) · [0.8（云同步、AI 助手访问）](docs/design-0.8.md)。给 AI 助手看的：[Agent API 指南](docs/agent-api.zh-CN.md)（中文，[英文版](docs/agent-api.md)）。其余文档均为英文。Android 版（学时 / StudyHour：Kotlin + Jetpack Compose）位于 `android/`，但自 2026-11-30 起不再更新，新版本只发布 iOS：[docs/android-plan.md](docs/android-plan.md)、[android/README.md](android/README.md)。

## 功能

### 课表

- **课程**：手动添加、编辑、删除。每门课包括名称、教师、教室、星期、起始节次和节数、上课周次以及单双周。颜色自动分配，时间冲突会被标出。
- **导入**：粘贴 CSV 文本或从表格里复制的行，或打开 `.csv`/`.txt` 文件（设置 → 导入课程…，或空课表上的按钮）。保存前会先预览要导入的课程、冲突以及无法识别的行。课表里已有的课程会被跳过，也可以选择替换全部现有课程。见[导入格式](#导入格式)。
- **课程列表 + 排课**：如果只知道有哪些课（名称、教室、教师），可以每行输入一门，例如 `高等数学 A101 李老师`，再把它们排到课表上。使用 **+ → 排课**，或空课表上的**输入课程列表…**。排课时下方托盘列出你的课程：选一门，设好节数和单双周，再点空格子，每点一下就把这门课排在那里，整学期有效。课块会自动缩短，不会压到下一门课。排课时课表会显示所有周的课程，不在当前周的会变淡。托盘里的**周末**开关会加上周六和周日。点已排好的课块可以在编辑器里调整周次或节数；在托盘里长按一门课可以把它从列表中移除。
- **导出**：设置 → 导出为 CSV，把课程以同样格式导出为 UTF-8 CSV 文件（Excel 可直接打开），导出的文件可以再次导入。
- **上课实时活动**（v0.3）：从提醒时间（课前 0–60 分钟，设置 → 提醒）到下课，每节课都会出现在灵动岛和锁屏上：上课前是带教室的开课倒计时，上课后显示“09:40 下课”和进度条，以及这节课下课后要做的待办。在 iOS 26 上，会提前安排接下来 4 节课，由 iOS 自行启动；自 v0.7.1 起与上课提醒一起静默启动，iOS 没有启动的那一节会在下次打开应用时补上（设置 → 提醒 → **1 分钟后测试**可用一节模拟课试一下）。在 iOS 17/18 上，需要在这段时间内打开应用才会启动（例如点开上课提醒）。由于没有服务器，它无法自行结束：可以点 ✕ 关闭，应用打开或后台刷新时会结束已下课的活动，iOS 也会在 8 小时后结束它。后一节课总会从已结束的课手中接过灵动岛，上一节下课后下一节就会出现。
- **上课提醒**：每节课前 0–60 分钟发送本地通知。自 v0.7.1 起，无论有没有实时活动，每节课都会有提醒，因为 iOS 并不总会启动预定的实时活动；两者都有时，由提醒负责响铃。
- **学期**：设置开学第一天和总周数，应用会自动算出当前是第几周。
- **作息时间**：设置每天有几节课以及每节的上下课时间，默认每天 12 节。
- **周课表**：周一到周五，有周末课程时加上周六、周日。用箭头、周次菜单或左右滑动切换周次，点空格子可在那里添加课程。自 v0.7 起：柔和的课块（淡色底、同色文字和色条；可在设置里改为纯色），正在上的课带描边，今天那一列有一条红色的当前时间线。
- **期末考试**（v0.7.3）：每场考试有日期、独立的开始和结束时间（不受节次限制）、考场、座位号、备注和颜色；选择一门课即可带入它的名称、颜色和教室。星期栏上方有一条发光提示条，显示下一场考试和距今多久，点开是考试列表（即将到来和已结束）。考试所在的那一周，它会作为课块出现在课表上自己的时间段，带流光“考试”标签和发光边框，比普通课程更醒目。当天的考试会显示在“今天”页顶部。入口：**+ → 新建考试 / 期末考试**。考试不发送通知。自 v0.8.1 起，如果考试当天的某条待办写了另一个教室（比如考试是西4104，待办写着“高数考试 西6102”），“今天”页和期末考试列表会用黄色提醒你对照正式通知。
- **高亮**（v0.7.3）：课程和待办编辑器里的开关，打开后该课程或待办在课表和“今天”页上带同样的流光效果（Siri 的配色）。开启“减弱动态效果”时保持静止。
- **外观**（设置 → 外观）：自 v0.7.1 起默认为**玻璃**风格：今天、课表、专注和单词页都铺在壁纸上（六张内置的大块柔和图形壁纸、你自己的照片，或看过的专注壁纸），卡片、标签和按钮在 iOS 26 上使用 Liquid Glass，列表行为磨砂效果；**经典**风格保留暖色纸张质感，背景只用在课表后面。另外还可以选择柔和或纯色课块、淡化程度和课块不透明度（[docs/design-0.7.md](docs/design-0.7.md) §5）。
- **今天**：顶部是“正在上 / 下一节”卡片（自 v0.7 起），显示正在上的课（剩余时间、进度）或下一节课（时间、地点）以及还没完成的待办，下面按时间顺序列出当天的课程和待办。用箭头可以查看其他日期。
- **待办**（v0.3）：用 **+** 给任意一天添加待办：不限时间、指定时间（“12:00 取快递”），或者在当天某节课下课后（“高数下课后：交论文”）。有时间的待办会发送通知（到点时，或下课时），某节课的待办也会显示在它的实时活动里。可以勾选完成、左滑删除、点按编辑。自 v0.8 起，待办可以写**备注**，由 AI 助手添加的待办会标注**来自 Muse**。自 v0.8.1 起，之前没完成的待办会收进“今天”页一个折叠的**逾期**分组，可以**全部移到今天**（保留原来的时间）、**全部完成**或**全部删除**；单条右滑即可移到今天。
- **小组件**：主屏幕上，小尺寸显示正在上或下一节课，中尺寸显示今天剩下的课程。**待办**小组件（小、中、大）列出今天的待办，可以直接勾选完成；**专注**小组件（小）显示今天的专注时长和连续天数，可以开始一次 25 分钟的专注（或暂停、停止正在进行的专注）。主屏幕设为“透明”或“着色”时，iOS 26 会以玻璃效果绘制它们。小尺寸也可用于待机显示。锁屏上，矩形小组件显示正在上或下一节课及教室和教师，内联小组件显示在时钟上方（“高数 · 09:40 下课”“10:00 物理”），圆形小组件上课时显示进度环，否则显示下一节的开始时间。

### 专注（v0.3）

- 独立标签页里的**番茄钟**：设定目标（“高数复习”）和时长（15 分钟 – 4 小时，含休息），按 25 分钟专注、5 分钟休息、每四轮后休息 15 分钟进行（均可调整），也可以关闭休息，做一次连续倒计时。开始前会显示计划（“5 轮专注 · 共 2 小时专注 · 21:30 结束”）。
- **进行中**：显示当前阶段和剩余时间，可以暂停/继续、跳过休息、停止；灵动岛和锁屏上也一样，带暂停和停止按钮。每次切换阶段和结束时都会发通知，应用在前台时也会。
- **背景声音**：雨声、屋檐雨、篝火、机舱、海浪、溪流、夏夜、火车、咖啡馆，均为 Freesound 上的公有领域录音（CC0，[来源](content/sounds/SOURCES.md)），无缝循环。离开应用或锁屏后继续播放，可与音乐混音，进行中也能切换。
- **记录**：今天的专注时长和最近的几次专注；左滑可删除，或打开**全部记录**（按天分组，可清除记录）。
- **壁纸**（v0.6）：每次专注会在倒计时后面随机显示一张最近没出现过的高清照片，附摄影师署名和换一张按钮。共 30 张 Unsplash 照片（Unsplash 许可，[来源](content/wallpapers/SOURCES.md)），存放在后端公开的 `wallpapers` 存储桶中，由 `focus_wallpapers` 表列出（无需账户）；每张只下载一次并缓存，离线专注也能用。可以关闭。
- **界面**（v0.7）：计划卡片按比例展示本次的专注和休息，提供常用时长（25 / 50 / 90 分钟 / 2 小时）；番茄钟节奏设置默认收起；专注时全屏显示（照片铺满屏幕，屏幕保持常亮）。设计说明：[docs/design-0.7.md](docs/design-0.7.md)。

### 存储空间（v0.6）

- **设置 → 存储空间**列出专注记录、已完成的待办、助手对话、保存的 AI 回答、AI 用量统计、已下载的壁纸和其他缓存文件，以及它们的数量和大小，可以任选清除。课表、未完成的待办、背单词进度和 AI 连接永远不会在这里被清除。

### 单词（考研英语词汇，v0.2）

- **账户**：邮箱 + 密码。注册和重置密码都通过 Supabase 邮件里的链接完成，链接会打开应用（URL scheme `io.github.hilbert0619.coursetable://auth-callback`）并自动登录。退出登录会清除这台 iPhone 上的单词数据；删除账户会连服务器上的数据一并删除。
- **词书**：内置**考研词汇**，共 4,801 个被 ECDICT（MIT 许可）标记为考研的词条，按词频从高到低排列。只需下载一次，之后保存在手机上，可离线学习。也可以导入自己的词表：每行一个单词（释义自动从词典补全），或 CSV（`word, meaning, phonetic, pos, example`）。左滑可重命名或删除。
- **今天**：今日新词完成数与目标、剩余复习数、根据你自己的速度估算的用时、进度，以及考试倒计时和要背完整本书所需的速度。
- **学习**：先学到期的学习步骤，再复习到期的单词，最后学新词。新词先显示单词页，再做一道选择题检验（**我认识**可跳过）。复习按你选择的方式提问：**回忆并自评**（忘了 / 模糊 / 记得 / 简单，每个选项都显示下次复习时间）、**选择题**、**拼写**（美音/英音发音、提示、逐字母比对），或**混合**。每次作答都立即保存，中途退出也不会丢失进度；结束时显示总结。
- **排程**：FSRS-6 在手机上运行（VocabKit），目标记忆保持率 0.9，可调整。学习日从凌晨 04:00 开始，所以深夜学习算作前一天晚上。
- **搜索**已下载的单词，支持英文前缀、变形、相近拼写或中文释义。**单词页**有发音、释义、英文释义、词形变化、所属考试词表和你的学习进度。**收藏**和**难词**（遗忘两次及以上）各有单独列表。
- **统计**：今日情况、连续学习天数、30 天每日单词数、正确率趋势、已学单词按到期时间分布，以及词书进度。每个阈值都写得清清楚楚。
- **同步**：作答记录以只追加的日志保存，并自动上传（启动时、学习结束后、回到应用时）或通过**立即同步**上传；卡片状态由日志重放得出，所以两台设备之间不会冲突。离线也能学习。

### AI 帮助（v0.4，可选）

使用你自己的 API key（[规格](docs/ai-spec.md)）：请求直接从 iPhone 发到你选择的服务商，不经过 CourseTable 的服务器；不配置连接时，应用和以前一样使用。

- **设置 → AI 帮助**：从预设添加连接（DeepSeek、通义千问、Kimi、智谱 GLM、豆包和硅基流动在中国大陆无需 VPN 即可使用；还有 OpenAI、Claude、Gemini、OpenRouter；局域网里的 Ollama / LM Studio；或任意兼容 OpenAI 的地址），粘贴 key（只保存在这台 iPhone 的钥匙串里），选择或加载模型，然后测试。每个连接都会显示每月的请求数和 token 用量。
- **单词页**：讲解、记忆、辨析、搭配，流式输出并保存在手机上，再次打开不再消耗用量。选择题或拼写答错后，点**为什么？**会解释错在哪里。
- 单词页和助手里的**长难句**和**作文批改**（英语一/二）：粘贴文本，或在手机上识别照片里的文字。
- 待办编辑器里的**快速添加**：输入“明天高数课后交论文”，自动填好标题、日期和“高等数学下课后”，供你确认。
- **助手**（今天页和单词页上的 ✨）：对话保存在手机上；只有在你打开相应开关时，才会把本周课程和你的难词提供给模型。
- 回答会标注“AI 生成 · 模型名”。判断答案对错仍以词典为准。

### AI 助手（v0.5，可选）

使用支持工具调用的模型时（[规格](docs/ai-agent-spec.md)），助手可以直接操作应用：

- 它会**自己查资料**：你的待办、课程、专注记录和背单词进度（今日计划、连续天数、正确率、难词、某个单词的记录、考试进度）。每次查询都会显示一行小字（“查看了你的待办”）。
- 它以**卡片形式提出修改**：添加、修改、完成或删除待办（“提醒我明天高数下课后交论文”）、添加课程，或开始一次专注。在你点**确认**之前什么都不会改变；确认后，只要对话还开着，就可以**撤销**。
- **拍照导入课表**：导入课程 → 从照片导入（AI），或在助手里发一张照片。支持识图的模型会收到照片本身；否则由这台 iPhone 识别文字及其位置，只把文字发出去。识别出的课程总会先进入导入预览供你检查；照片里的作息时间也会一并提供。
- 单词 → 统计里的**分析我的进度**会带着这个请求打开助手。
- 设置 → AI 帮助：每个连接都可以设置**使用应用工具**、**模型可识别图片**和可选的**图片模型**（例如智谱 GLM 用 `glm-4.6v-flash`，通义千问用 `qwen3-vl-plus`）；测试连接时也会检查工具调用和图片识别。

在 Android（学时 0.5）上，AI 帮助和 AI 助手的工作方式相同，基于同一套逻辑（`android/core` 中的 `aikit` 包，用同一组共享用例测试）。key 用手机 Android Keystore 中的密钥加密，并且不进入备份；照片中的文字由 ML Kit 在手机上识别（支持 64 位 ARM 手机，即几乎所有在用的手机）。

### 云同步（v0.8，可选）

- **设置 → 云同步**，使用单词页的同一个账户。默认关闭，需在每台设备上为每个账户单独打开。
- **同步内容**：学期、作息时间、课程（含高亮）、期末考试、待办（含备注）和专注记录。排课用的课程列表不同步。
- **以 iPhone 上的数据为准。**离线时一切照常；改动会先排队（状态显示上次同步时间和“1 项改动待上传”），等联网后再上传。启动时、回到前台时、编辑后约 5 秒，以及点**立即同步**时都会同步；失败后会自动重试。自 v0.8.1 起还会向 iOS 申请**后台刷新**，在应用关闭时拉取 AI 助手添加的待办并安排提醒；同步时也会先拉取待办。
- **冲突处理**：以最后一次编辑为准，按编辑发生在设备上的时间判断。删除也会同步（标记为已删除），不会“复活”。一台设备第一次同步时，以账户里的数据为准，而不是设备上的默认值，所以新手机或重装后能找回全部数据。
- **退出登录**会保留 iPhone 上的课表和待办（单词页则会清除本机数据）。给一个这台 iPhone 从没同步过的账户打开同步时，会先确认，因为这台 iPhone 的课表会并入那个账户。
- 后台刷新何时运行由 iOS 决定（通常不到每小时一次，关闭“后台 App 刷新”时不会运行），所以别处的改动有时仍要等打开应用才出现。

### AI 助手访问（v0.8，可选）

供 Muse 这类个人 AI 助手使用，让它能避开上课时间安排提醒，也能帮你维护课表（[给 AI 助手的指南](docs/agent-api.zh-CN.md)）：

- **设置 → 云同步 → AI 助手访问**：新建一个令牌（`ctk_…`）。令牌只显示一次，可点**拷贝令牌**和**拷贝给 AI 助手的设置**；服务器上只保存它的哈希值。最多 10 个令牌，每个都显示允许的操作和上次使用时间；自 v0.8.1 起令牌可以设置**到期时间**（7 天、30 天、90 天或一年）。左滑即可撤销，撤销后立即失效。
- **允许它改什么**（v0.8.1；默认全部关闭，新令牌只能读取）：**添加待办**、**编辑和完成待办**、**添加和编辑课程**（包括学期日期和作息时间）、**添加和编辑考试**，以及**删除**待办、课程和考试。之后轻点令牌即可修改。
- **最近改动**（v0.8.1）列出 AI 助手做的每一次改动，并注明是哪个令牌；点**撤销**会在你所有设备上恢复原来的样子，除非这一项之后又被改过。
- **`agent-read`**（`view=today|week|now|focus|exams|timetable`）：今天或某一周的课程（已按单双周和起止周计算）、考试和待办；*此刻*是否在上课或考试、下一节课和下一段空闲时间；当天的空闲时段；每天的专注时长和连续天数；之后的考试及距今天数；整张课表及每门课的 id。
- **`agent-write`**（POST，v0.8.1）：一次最多 50 项改动，要么全部生效、要么全部不生效，可以先试运行检查；不认识的字段和超出 App 范围的值会被拒绝，课程或考试时间重叠会作为提醒返回。每天最多 300 次改动、50 条待办。**`agent-todo`**（POST，v0.8.0）仍可添加待办。AI 助手添加的待办会出现在“今天”页并标注**来自 Muse**，和其他待办一样按时提醒。
- 这三个 Supabase Edge Function 不持有 service-role key：它们用公开 key 调用数据库函数，由数据库校验令牌及其权限，并且只动令牌所有者的数据。

## 导入格式

每行一门课。列之间用逗号、制表符（从表格粘贴时）、分号或全角逗号 `，` 分隔，分隔符会自动识别。如果某个字段里含有分隔符，请用双引号括起来，例如 `"1-8,10-16"`。

| 列 | 可识别的表头名称 | 必填 | 示例 |
|---|---|---|---|
| 名称 | `name`、`course`、`课程`、`课程名称`… | 是 | `Advanced Mathematics`、`高等数学` |
| 教师 | `teacher`、`教师`、`任课教师`… | 否 | `Li`、`李老师` |
| 教室 | `room`、`location`、`教室`、`上课地点`… | 否 | `A101` |
| 星期 | `weekday`、`day`、`星期`、`周几` | 是 | `1`–`7`、`Mon`、`Monday`、`周一`、`星期三`、`日` |
| 节次 | `periods`、`time`、`节次`、`上课时间` | 是 | `3`、`1-2`、`第1-2节`、`1,2`，或时间段 `08:00-09:40`（按你的作息时间匹配） |
| 周次 | `weeks`、`周次`、`起止周` | 否（默认整学期） | `1-16`、`1-16周`、`1-15单`、`2-16(双)`、`1-16 odd`、`1-8,10-16`、`1,3,5,7` |

- 有表头行时（中英文均可），各列顺序随意，无法识别的列（备注、学分等）会被忽略。
- 没有表头行时，顺序必须是 `名称, 教师, 教室, 星期, 节次, 周次`。
- 无法用一个区间表示的周次，或不连续的节次，会拆成几门同名、同色的课程。
- 空行和以 `#` 开头的行会被跳过。文件编码可以是 UTF-8、UTF-16 或 GB18030（中文版 Windows 上 Excel 保存的格式）。
- 导入界面的**填入示例**会按应用当前语言填入一段示例。

```csv
课程,教师,教室,星期,节次,周次
高等数学,李老师,A101,周一,1-2,1-16周
物理实验,赵老师,实验楼3,周四,5-7,1-15单周
数据结构,陈老师,C305,周五,1-2,"1-8,10-16周"
```

## 仓库结构

```
CourseKit/            包含全部课表和背单词逻辑的 Swift 包，可在 Windows、Linux 和 macOS 上构建和测试
  Sources/CourseKit/    LocalDate、TimeOfDay、Semester、PeriodSchedule、Course、Timetable、WeekGrid、ScheduleSnapshot、
                        CSV + CourseImport + ImportPlan（导入/导出）、CourseTemplate（课程列表 + 排课）、Reminders、
                        ClassActivities（实时活动的时间窗口和计划）、Todos、Focus（番茄钟计划与运行）、Exams、
                        CloudSync（同步行、指纹和同步账本）
  Sources/VocabKit/     背单词（docs/vocabulary-spec.md）：FSRS-6 + Scheduler、StudyClock、DailyPlan、
                        StudySession、AnswerGrader、ChoicePool、WordEntry、ECDICT + ContentFile + SeedSQL、
                        WordListImport、WordSearch、VocabStats、SyncMerge、AuthLink
  Sources/VocabContent/ `vocab-content` 工具：ECDICT 的 ecdict.csv → content/kaoyan-ecdict.csv → Supabase 种子迁移
  Sources/AIKit/        AI 帮助（docs/ai-spec.md）：AIProvider 预设、AIConnection 请求（兼容 OpenAI 和
                        Anthropic 两种格式）、SSEParser + AIStreamDecoder、AIError、AIPrompts、TodoDraft、MarkdownBlock、
                        SentenceWords；AI 助手（docs/ai-agent-spec.md）：AITool + JSONValue、两种格式的工具调用、
                        AIAgentSession、AppTools（基于 AgentWorld 快照的应用工具）、TimetablePhoto
  Tests/                Swift Testing 单元测试（CourseKitTests、VocabKitTests、AIKitTests）
content/              由 ECDICT 生成的词表（MIT，见 content/ECDICT-LICENSE）；content/.cache/ 存放下载的源文件，
                      不提交；sounds/ 和 wallpapers/ 列出录音和照片的来源
CourseTable/          iOS 应用 target（SwiftUI 视图、SwiftData 记录、资源）
  Reminders/            Alerts.sync：上课实时活动（ClassLiveActivities）、上课和待办通知
  Planner/              Planner.store（待办、专注记录；PlannerSchemaV3）和 PlannerModel
  Sync/                 云同步：PlannerSync（账本、拉取、上传、重试）、PlannerCloud（服务器协议，由 SupabaseBackend
                        实现；包括 AI 助手令牌）、DemoPlannerCloud（内存实现，用于测试和 -syncDemo）
  Focus/                FocusEngine（进行中的专注、它的实时活动和通知）、FocusView、
                        SoundPlayer（无缝循环）、WallpaperStore（倒计时照片：列表、挑选、下载、缓存）
  Sounds/               sound-<id>.m4a，由 tools/make_sounds.py 根据 content/sounds/sources.json 生成
  AI/                   AIStore（连接、钥匙串里的 key、用量、保存的回答和对话）、AITransport（URLSession；
                        -aiDemo 时使用带脚本化工具调用的 DemoAITransport）、AIRun、AISettingsView、WordAIHelp、
                        StudyToolsViews、TextScanner、AssistantView（对话、工具行和修改卡片）、AgentRun（助手的
                        各轮调用；AgentContext 读取和修改应用数据）、TimetablePhotoReader（照片 →
                        识图模型或本机文字识别 → CSV）
  Vocabulary/           单词页：VocabApp.swift（协调者：登录状态、邮件链接、退出登录；发音）
    Backend/              VocabBackend 协议 + DTO；SupabaseBackend（唯一使用 supabase-swift 的文件）；
                          DemoBackend + VocabDemo（内存实现，用于测试、预览和 UI 测试）
    Store/                VocabRecords（SwiftData，独立的 Vocabulary.store，VocabSchemaV1 + 迁移计划）、
                          VocabModel（由作答日志重放的卡片、计划、搜索）、SyncEngine
    Views/                WordsTab（登录）、WordsHomeView、StudySessionView、WordDetailView（+ 搜索、列表）、
                          BooksView（+ 导入）、VocabStatsView、VocabSettingsView、WordComponents
CourseTableWidget/    WidgetKit 扩展：小组件、上课和专注的实时活动
Shared/               同时编译进应用和小组件的代码与字符串（配色、快照文件、Localizable.xcstrings）
CourseTableTests/     应用级测试，在 CI 的 iOS 模拟器中运行（课表 + VocabTests）
CourseTableUITests/   驱动应用并截图的 UI 测试（Screenshots 工作流）
CourseTable.xcodeproj Xcode 项目（同步文件夹：新文件会被自动识别）
supabase/             后端：config.toml（包括公开存储桶 `wallpapers` 和 Edge Functions）、
                      migrations（表结构 + 行级安全、生成的单词内容、专注壁纸、计划同步和
                      AI 助手令牌、AI 助手的改动及其记录）、functions/（Edge Functions agent-read、agent-todo
                      和 agent-write；_shared/agenda.ts
                      及其 Deno 测试）、wallpapers/（存储桶里的图片）、tests（pgTAP + api/smoke.sh）、
                      remote-auth.json（云端登录选项）、checks/
docs/                 规格说明、开发记录、设计说明和 Agent API 指南（中英文）
tools/                check_strings.py、add_strings.py（zh-Hans 字符串）；xcresult_crash.py、xcresult_screenshots.py
                      （从下载的 CI 结果包中提取崩溃报告和命名截图）；make_sounds.py；
                      make_wallpapers.py（Unsplash 照片 → supabase/wallpapers 及其数据行；需要 Pillow、httpx）
.github/workflows/    CI：coursekit.yml（Linux）、ios.yml（macOS + 模拟器）、backend.yml（Linux），以及手动运行的
                      screenshots.yml、ipa.yml、backend-deploy.yml、sounds.yml（Linux）
```

各部分如何配合：

1. **CourseKit** 包含课表模型和全部规则：周次、单双周、作息时间、冲突、当前和下一节课，以及课表网格布局。它不依赖 UIKit、SwiftUI 或 SwiftData，所以能在任何支持 Swift 的地方编译。
2. **应用**用 SwiftData（`CourseRecord`、`SettingsRecord`）保存课程和设置，把它们转换为 `CourseKit.Timetable` 再渲染。
3. **小组件**从不打开数据库。课表一有变化，应用就把一个带版本号的小型 JSON 快照写入共享的 App Group 文件夹（`Shared/SnapshotStore.swift`）。小组件读取这个快照，并用 CourseKit 生成时间线，在每节课的开始和结束处各有一个条目。
4. **导入**先由 `CourseImporter` 处理（文本 → 课程 + 每行的问题），再由 `Timetable.planningImport` 处理（跳过重复、分配颜色、给出导入后的课表用于冲突检查）。`ImportView` 只负责展示计划并插入 `plan.added`。
5. **提醒**：`Timetable.upcomingReminders` 选出接下来的课程，`CourseTable/Reminders/ClassReminders.swift` 把它们变成本地通知，并替换掉待发送的那一批。
6. **单词**：`VocabApp` 持有登录状态、一个 `VocabModel` 和一个 `SyncEngine`。模型把单词内容、词书、作答日志、收藏和设置保存在 `Vocabulary.store` 中，这是一个与课表分开的 SwiftData 文件。卡片本身不保存：由 VocabKit 的 `Scheduler` 从作答日志重放得出。`SyncEngine` 与一个 `any VocabBackend` 通信：应用里是 `SupabaseBackend`，测试和 `-uiTesting` 时是 `DemoBackend`。服务器上，Postgres 行级安全保证每个学习者的数据互不可见，作答记录只能追加（客户端 UUID，服务器盖 `received_at` 时间戳）。详见 [docs/vocabulary-spec.md](docs/vocabulary-spec.md)。
7. **云同步**：`PlannerSync` 把每条记录的指纹与每个账户的账本（服务器上一次拥有的内容）对比，所以任何修改数据的地方都不需要改动。它先拉取每张表自上次游标以来变化的行，应用其中较新的，再分批上传本地改动。服务器上由触发器保留 `edited_at` 最新的版本并盖上 `updated_at`，行级安全保证每个用户的数据互不可见。AI 助手的 Edge Function 通过 `agent_snapshot`、`agent_add_todo` 和（0.8.1 起）`agent_apply` 访问数据，它们会校验令牌的哈希和权限；`agent_apply` 会把每次改动记进 `agent_activity`，App 里的撤销调用 `undo_agent_activity`。详见 [docs/design-0.8.md](docs/design-0.8.md)。

## 在 Windows 上开发

这台电脑上已安装：Swift 6.4 工具链、Visual Studio 2022 C++ 工具、Windows 11 SDK、Git、GitHub CLI，以及带 Swift 扩展的 VS Code。

```bash
cd CourseKit
swift build
swift test
```

- `swift test` 会打印一条警告：*reference to type 'wchar_t' broken by a context change*。这是 Windows 上 Swift 已知的模块警告，无害。
- 如果找不到 `swift`，请新开一个终端。PATH 的修改只对新启动的程序生效。
- 在 VS Code 中打开仓库文件夹，即可在 `CourseKit` 里获得代码补全。应用和小组件的代码也可以在 Windows 上编辑，但只有 CI（或 Mac）能编译。

日常工作流程：

- 新增 Swift 文件时，直接放进 `CourseTable/`（应用）、`CourseTableWidget/`（小组件）、`Shared/`（两者共用）或 `CourseTableTests/`。Xcode 项目使用同步文件夹，所以永远不需要编辑 `project.pbxproj`。
- 新增界面文字：在代码里用英文写（`Text("…")` 或 `String(localized: "…")`），再把这个 key 及其 `zh-Hans` 翻译加入 `Shared/Localizable.xcstrings`。`python tools/add_strings.py translations.json` 会按 Xcode 写入的格式添加 key，`python tools/check_strings.py` 必须报告没有缺失。
- 应用测试在 CI 上崩溃时，下载 `TestResults` 产物并运行 `python tools/xcresult_crash.py <文件夹>`：它会打印每次崩溃的信息和崩溃线程，不需要 Xcode。如果缺少 `screenshots` 产物，`python tools/xcresult_screenshots.py <UITestResults 文件夹> <输出目录>` 可以从 `UITestResults` 产物中保存命名截图。
- 不要用 Windows PowerShell 5.1 的 `Get-Content`/`Set-Content` 读写 UTF-8 文件：它会弄乱中文，还会加上 BOM。
- 新逻辑放进 CourseKit，并先写测试。这是唯一能在本地运行的部分。
- `.gitattributes` 强制使用 LF 换行，所以 Windows 和 Mac 上的编辑不会互相冲突。

## 持续集成

| 工作流 | 运行环境 | 触发时机 | 内容 |
|---|---|---|---|
| `CourseKit` | Ubuntu，`swift:6.4` 容器 | 涉及 `CourseKit/` 的推送/PR | `swift build` + `swift test` |
| `iOS` | `macos-26`（Xcode 26.x） | 涉及应用、小组件、共享代码、项目或 CourseKit 源码的推送/PR | `xcodebuild test`：构建应用和小组件，在最新的 iPhone 模拟器上运行 `CourseTableTests` |
| `IPA` | `macos-26` | **仅手动** | 为 iPhone 构建 Release 版，带权限配置做临时签名，上传 `CourseTable.ipa`（应用 + 小组件，iOS 17+），供侧载工具使用（iloader、SideStore、AltStore、LiveContainer） |
| `Screenshots` | `macos-26` | **仅手动** | 运行 UI 测试（`CourseTableUITests` scheme）并上传 `screenshots` 产物：每个主要界面的中英文截图，课程列表、排课和导入流程，期末考试、云同步和 AI 助手访问，以及单词页（注册、一次完整学习、每种题型、所有单词界面） |
| `Backend` | Ubuntu | 涉及 `supabase/` 的推送/PR | 启动带 Edge Functions 的本地 Supabase，应用迁移，运行 pgTAP 测试（表结构、内容、行级安全、同步、AI 助手令牌、AI 助手的改动和撤销）、AI 助手视图的 Deno 测试，以及 HTTP 冒烟测试（包括所有 Agent API 用例） |
| `Sounds` | Ubuntu | **仅手动** | 用 ffmpeg 根据 `content/sounds/sources.json` 生成专注声音（无缝循环、-20 LUFS、AAC），并上传 `sounds` 产物，放入 `CourseTable/Sounds/` |
| `Backend deploy` | Ubuntu | **仅手动**（由项目所有者启动） | 把迁移推送到云端项目，部署 Edge Functions（`agent-read`、`agent-todo`、`agent-write`），按需应用 `supabase/remote-auth.json`，并检查结果；需要 `SUPABASE_ACCESS_TOKEN`、`SUPABASE_DB_PASSWORD` 两个 secret 和 `SUPABASE_PROJECT_REF` 变量 |

仓库自 2026-10-09 起公开，所以 GitHub Actions 的标准运行器（包括 macOS）免费且没有每月额度限制（运行的计费时长显示为 0）。一次普通的 `iOS` 运行约 5–9 分钟，`Screenshots` 约 22 分钟（只跑部分测试约 15 分钟），`IPA` 约 3 分钟。iOS 任务只在相关文件变化时运行，并会取消被取代的旧运行。安全设置：已开启密钥扫描和推送保护，来自 fork 的工作流需要为所有外部贡献者审批，工作流令牌为只读。

没有 Mac 也能看到应用的样子：运行 **Actions → Screenshots → Run workflow**（或 `gh workflow run screenshots.yml`），再用 `gh run download <run-id> -n screenshots` 下载产物。为节省时间，可以只跑部分测试：`gh workflow run screenshots.yml -f only=CourseTableUITests/WordsUITests/testWordsScreenshotTour`（`xcodebuild -only-testing` 的取值，用逗号分隔）。UI 测试用 `-uiTesting` 启动应用，因此它使用内存存储和演示单词后端，从不联网，也不会写入小组件快照或安排通知。`-demoData` 添加一份演示课表；`-vocabDemo` 登录一个有两周作答记录、30 个单词和考试日期的演示学习者；`-vocabMode recognition|choice|spelling|mixed` 设置该学习者的复习题型；`-liveActivityDemo before|during|switch` 启动一个演示的上课实时活动；`-focusDemo` 打开正在进行专注的专注页；`-examDemo` 添加考试和高亮；`-syncDemo` 用内存服务器打开云同步，并带一个 AI 助手令牌、它最近的改动和一条来自 Muse 的待办；`-overdueDemo` 添加几条之前没完成的待办；`-widgetDemo` 让应用照常写入小组件快照。使用 `-demoData` 时，今天还会多出几条演示待办。要手动运行测试，使用 **Actions → iOS → Run workflow** 或 `gh workflow run ios.yml`。常用命令：`gh run list`、`gh run watch`、`gh run view --log-failed`。

## 以后在 Mac 上打开项目

1. 从 App Store 安装 Xcode 26 或更新版本，在 **Xcode → Settings → Accounts** 中登录你的 Apple ID。
2. 克隆并打开项目：
   ```bash
   git clone https://github.com/Hilbert0619/CourseTable.git
   open CourseTable/CourseTable.xcodeproj
   ```
3. 选中 **CourseTable** target，打开 **Signing & Capabilities**，选择你的 **Team**。对 **CourseTableWidgetExtension** 做同样的操作。如果 Xcode 提示 bundle ID 已被占用，在两个 target 中修改 `io.github.hilbert0619` 前缀。
4. 选择一个 iPhone 模拟器，或通过 USB 连接你的 iPhone，然后点 **Run**（⌘R）。任何视图文件里都可以用 SwiftUI 预览（**Editor → Canvas**）。
5. 免费 Apple ID 的注意事项：装到自己 iPhone 上的应用 7 天后过期（重新运行一次即可）。如果 Xcode 提示你的团队不支持 **App Groups**，就从两个 target 中移除这项能力。应用仍然可用，但小组件会一直显示“打开课程表…”，直到用付费团队签名。如果修改了 App Group ID，请同时更新两个 `.entitlements` 文件和 `Shared/SnapshotStore.swift`。
6. TestFlight 和 App Store 需要付费的 Apple Developer Program。

在 Mac 上不需要重新生成任何东西。仓库里的 Xcode 项目就是真正的项目。

## 设计说明

- **周**从周一到周日。第 1 周是包含所选开学日的那一周。单双周按周次计算（第 1 周为单周）。
- **不带时区的日期**：学期日期是 `LocalDate` 值（年、月、日），天数用整数计算。因此周次永远不会因时区或夏令时而偏移。
- **快照版本**：`ScheduleSnapshot` 的 JSON 结构变化时，会递增 `ScheduleSnapshot.currentVersion`。小组件会忽略比它能理解的版本更新的快照。
- **提醒窗口**：iOS 每个应用最多保留 64 条待发送的本地通知：上课 40 条（`Timetable.maxScheduledReminders`，约两周）、待办 12 条、专注阶段切换 10 条、备用 2 条。每类只替换自己的通知。应用每次回到前台，以及课表或提醒设置变化时，都会重新安排。如果超过这个窗口没有打开应用，提醒会停止，直到再次打开。时间已过的提醒会被跳过。提醒设置按设备保存（`UserDefaults`），不在 SwiftData 存储中。
- **导入颜色**：与现有课程同名的课程沿用那门课的颜色，其他名称分配使用最少的调色板颜色。课程列表也遵循同样的规则。
- **SwiftData 结构**：课表存储包含 `CourseRecord`、`SettingsRecord`、`CourseTemplateRecord`（课程列表）和 `ExamRecord`；单词页有自己的文件 `Vocabulary.store`（`VocabSchemaV1` + `VocabMigrationPlan`）；待办和专注记录在 `Planner.store` 中（`PlannerSchemaV3` + `PlannerMigrationPlan`：V2 加入高亮，V3 加入待办的备注和来源）。进行中的专注保存在 `UserDefaults` 里。应用现在已经在手机上保存真实数据，所以任何模型改动都需要新的 `VersionedSchema` 和迁移阶段。课表存储还没有版本化：它的第一次改动必须先把现有模型描述为 V1。
- **同步时间**：`edited_at`（设备上做出编辑的时间）决定哪次编辑生效；`updated_at`（由服务器盖章）只作为拉取变化的游标。因此迟到上传的旧编辑无法覆盖较新的编辑，设备时钟不准也不会导致漏掉数据行（每次拉取与上一次重叠 120 秒）。
