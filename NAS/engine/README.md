# 手机排餐引擎

飞牛网关用标准输入传入一条 JSON 请求，Swift 进程在标准输出写出一条 JSON 结果后退出。引擎复用 Mac 的食材库、份量计算、库存、咖啡、加餐和训练安排，不读取本机偏好、文件系统里的用户档案、定位信息或网络。请求以网关持有的当前版本为准，手机只指定要做的操作。网关负责认证、修订号检查和原子保存。

## 交互约定

- 每次都传入 `document`，结构由 Mac 的 `SyncDocument` 定义。它是私有数据，不能当作手机页面的 JSON 响应。
- `mode = validate` 只校验并返回 `document`。手机请求 `mode = view` 返回 `view`。执行 `mode = action` 后返回新的 `document` 及重新计算的 `view`。
- 网关提供 `today` 和 `day` 两个不带时间的公历日期，格式为 `YYYY-MM-DD`。当前服务以北京时间判定今天。手机跨过午夜提交昨天的进餐确认时会被拒绝。
- 失败只返回非空的 `error` 字符串，不返回可写入的文档。网关未收到合法结果时应保留之前的版本。
- `view.targets` 描述当前个人资料。回看已经记录的餐单时使用 `view.dayTargets`。两餐均可称重时提供 `view.mealEstimate`，不包含另外加入的拿铁用奶或加餐。
- `view.newStockStartsTomorrow` 决定新货是否明天起排。不能用确认餐数代替判断，标记库存用完也会触发延后，纯外食不会。
- `view.workout` 只使用六小时内的有效预报，并忽略今天之前的预报。手动天气优先于同步的预报。

### 操作字段

所有动作都在 `action` 对象中。问号表示可省略。餐位 `slot` 为 `first` 或 `second`。

| type | 其余字段 | 行为 |
| --- | --- | --- |
| confirm、undo、restore | slot | 今日确认、撤销或恢复原餐单 |
| swap | slot、name、replacement | 必须匹配当前服务端推荐的替代项 |
| snack、undoSnack | snack 需要 id | 今日记录或撤销加餐，按原始扣减记录恢复库存 |
| away、sick | enabled、through? | 从选中日期起标记到截止日，最多含首尾 366 天 |
| location | slot、location | 在 home 与 out 之间切换，已记录的餐先撤销 |
| ruofan | enabled | 在家第一餐的代餐选项 |
| coffee | choice、milk?、makeUsual? | americano、latte、skip 或 usual，拿铁用奶 25 至 600 克 |
| weather | rain、temperature? | 传 false 且省略温度可恢复自动预报 |
| saveItem | name、grams?、weight?、id? | 新建或累计同类库存，指定 id 则改剩余总量。称重方式为 raw 或 prepared |
| defer | id、enabled | 整项延后到次日或解除延后 |
| used、removeItem | id | 用完已识别食材或移除库存条目 |
| profile、clearProfile | profile 动作需要 profile | 重新验证个人目标能否排餐，或清除资料 |

## 隔离复验

在本目录执行以下命令，测试只使用合成档案。前两个样例文件分别为空文档与混合安排的示例文档。

```sh
Tests/build.sh
python3 Tests/check.py
python3 Tests/dates.py
jq '{mode:"view", today:"2026-05-11", day:"2026-05-11", document:.}' Tests/example.json | Tests/.local/engine | jq '.view'
```

两个 Python 测试也可在命令行末尾指定独立的可执行文件。正式包只使用上级目录的 `build-engine.sh` 编译成 Linux x86-64 文件，不包含本目录的合成数据或本地编译缓存。
