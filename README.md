# MealsAndTraining

Meals & Training 是一款 macOS 饮食和训练日历。它可以用本机资料估算饮食目标，给出在家两餐的食材克数，并结合库存、已确认的用餐记录和出差安排。

在 [GitHub Releases](https://github.com/LookUplus/MealsAndTraining/releases/latest) 下载最新的 macOS 通用版 ZIP，解压后将 App 拖进「应用程序」。支持 macOS 14 及以上、Apple 芯片和 Intel Mac。

## 开始使用

1. 在主窗口点「饮食目标」，填写年龄、身高、当前体重，选择估算公式和活动量。减重或增重时再填写目标体重。
2. 点「保存并排餐」，查看日历里的食谱、份量和两餐的能量与蛋白质估算。出差餐继续提供外食份量参考。
3. 在「家里食材」添加同名、同称重方式的食材会累加克数。需要校正剩余总量时，点该行的编辑按钮。确认吃完时，会按这餐实际用到的库存扣减。
4. 点日期下方的「查看两餐」或「23:30 加餐」可跳到相应位置。两餐都确认后，加餐会参考已记录的份量、额外的拿铁用奶和个人能量目标。按餐盘估份的外食会单独说明。

没有填写资料时，App 显示示例份量。已经确认的用餐记录可以在日期中查看。

## 从源码构建

需要带 Swift 6 和 macOS 26 SDK 的 Xcode 或 Command Line Tools。构建脚本先运行项目测试，再生成同时支持 Apple 芯片和 Intel 的本地签名应用。Liquid Glass 会在 macOS 26 及以上版本启用。

~~~sh
./build.sh ./build
open "./build/Meals & Training.app"
~~~

脚本会尝试用完整 Xcode 编译分层图标。仅有 Command Line Tools 或分层图标编译失败时，会自动使用随源码提供的备用图标。

## 本机数据

- 身高、体重、目标、库存和用餐记录存于本机应用偏好。可通过「饮食目标」里的「删除本机资料」移除个人资料。
- 天气功能按选择的城市或授权的位置向 Open-Meteo 获取预报。搜索会发送地名查询。手选城市的晚间预报会在本机缓存，离线重开时最多沿用六小时。设备定位坐标仅在内存中使用。
- 局域网查看由使用者手动开启，带链接的设备可查看餐单、库存和训练等页面内容。网页可显示按资料生成的食材份量，身高、体重、年龄和目标字段留在本机。

## 排餐依据

个性化功能面向 20–78 岁的一般成年人，内建食谱覆盖约 1,500–2,800 大卡。超出食谱范围或目标体重低于适用范围时，App 会提示调整。孕期、哺乳期和需要特殊饮食的人应另行评估。

- 使用 Mifflin–St Jeor 公式估算静息能量，乘以所选活动量系数。减重和增重使用温和的每日调整量，维持目标使用估算维持能量。数字用于排餐估算。[Mifflin–St Jeor 原始研究](https://pubmed.ncbi.nlm.nih.gov/2305711/) · [NIDDK 成人体重规划](https://www.niddk.nih.gov/health-information/weight-management/body-weight-planner) · [CDC 成人 BMI](https://www.cdc.gov/bmi/adult-calculator/)
- 用每公斤体重 0.8 克和约 16% 能量折算的蛋白质克数中较高者作为食谱下限，保留蔬菜、水果和可直接称量的份量。常规餐和代餐组合各自校验能量与蛋白质。[美国国家科学院蛋白质参考摄入量](https://www.ncbi.nlm.nih.gov/books/NBK614631/) · [WHO 健康饮食](https://www.who.int/health-topics/healthy-diet) · [USDA FoodData Central](https://fdc.nal.usda.gov/)
- 食材按库内数据估算。拿铁分用餐单内的牛奶，额外加的奶和晚间加餐另计。食谱主要估算能量和蛋白质。
