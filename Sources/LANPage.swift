import Foundation

enum LANPage {
    static func render(_ details: DayDetails, week: [DayPlan], pantry: [PantryItem], path: String) -> String {
        let day = details.plan.day
        let isToday = day == details.today
        let date = day.year == details.today.year ? day.dateTitle : "\(day.year)年\(day.dateTitle)"
        let location = details.plan.isAway ? "出门在外" : "在家"
        let stockNote = details.stockNote.map { #"<p class="stock-note">\#(escape($0))</p>"# } ?? ""
        let weekLinks = week.map { entry in
            let current = entry.day == day ? #" aria-current="date""# : ""
            return """
                <li><a href="?date=\(entry.day.key)"\(current)>
                <span>\(entry.day.shortWeekdayTitle) <small>\(entry.day.month)/\(entry.day.day)</small></span><b>\(escape(entry.weeklyWorkoutTitle))</b></a></li>
                """
        }.joined()

        return """
            <!doctype html>
            <html lang="zh-CN">
            <head>
              <meta charset="utf-8">
              <meta name="viewport" content="width=device-width, initial-scale=1">
              <meta name="color-scheme" content="light dark">
              <title>\(escape(date)) · Meals &amp; Training</title>
              <style>\(styles)</style>
            </head>
            <body><main>
              <header class="heading">
                <p class="app-name">Meals &amp; Training</p>
                <div class="date-line"><h1>\(escape(date))</h1><span class="pill">\(location)</span></div>
                <p class="muted">\(isToday ? "今天 · " : "")\(day.weekdayTitle)</p>
              </header>
              <nav class="day-nav" aria-label="切换日期">
                <a class="control" href="?date=\(day.addingDays(-1).key)">前一天</a>
                <a class="control today" href="./">今天</a>
                <a class="control" href="?date=\(day.addingDays(1).key)">后一天</a>
                <form method="get" action="\(escape(path))">
                  <label for="date">选择日期</label>
                  <input type="date" id="date" name="date" value="\(day.key)" required>
                  <button class="control" type="submit">查看</button>
                </form>
              </nav>
              \(workoutCard(details.plan, today: details.today))
              \(coffeeCard(details))
              \(mealHeading(details.lateSnack))
              \(stockNote)
              <div class="meals">
                \(mealCard(.first, details))
                \(mealCard(.second, details))
              </div>
              \(snackCard(details.lateSnack))
              <p class="guide muted">\(escape(details.measurementGuide))</p>
              <section class="card">
                <h2>一周训练</h2>
                <ul class="week">\(weekLinks)</ul>
              </section>
              \(pantryCard(pantry, today: details.today))
            </main></body>
            </html>
            """
    }

    private static func workoutCard(_ plan: DayPlan, today: PlanDay) -> String {
        let workout = plan.workout
        let minutes = workout.minutes.map { "<span>\(escape($0)) 分钟</span>" } ?? ""
        let timing = plan.isAway || workout.kind == .rest ? "" : " · \(WorkoutSchedule.hours)"
        let weather = plan.weatherNote.map { note in
            let source = plan.forecast == nil ? "手动天气 · " : ""
            return #"<p class="section-label">\#(source)\#(escape(note))</p>"#
        } ?? ""
        let forecast: String
        if plan.hasIndoorOption, let data = plan.forecast {
            forecast = #"<p class="section-label">\#(escape(data.summary)) · <a class="attribution" href="\#(escape(OpenMeteo.sourceURL.absoluteString))" rel="noreferrer">Open-Meteo</a></p>"#
        } else if plan.hasIndoorOption, !plan.isIndoor, let temperature = plan.weather.temperatureText {
            forecast = #"<p class="section-label">手动气温 · \#(escape(temperature))°C</p>"#
        } else if plan.hasIndoorOption, !plan.isIndoor, plan.day >= today {
            forecast = #"<p class="section-label">尚无晚间预报。可在 Mac 的「天气与通知」中查看。</p>"#
        } else {
            forecast = ""
        }
        let lesson: String
        if let url = workout.lessonURL, url.scheme == "https" {
            lesson = #"<a class="lesson" href="\#(escape(url.absoluteString))" rel="noreferrer">查看 Fitness+ 课程 ↗</a>"#
        } else {
            lesson = ""
        }
        return """
            <section class="card workout">
              <p class="section-label">运动\(timing)</p>
              <div class="workout-title"><h2>\(escape(workout.title))</h2>\(minutes)</div>
              \(weather)
              \(forecast)
              <p>\(escape(workout.detail))</p>
              \(lesson)
            </section>
            """
    }

    private static func coffeeCard(_ details: DayDetails) -> String {
        let coffee = details.coffee
        let choice = coffee.serving?.choice.title ?? "还没选咖啡"
        let milk: String
        if let serving = coffee.serving, serving.choice == .latte {
            milk = #"<p class="muted">牛奶 \#(serving.latteMilkGrams) 克 · \#(escape(coffee.milkDetail(isAway: details.plan.isAway)))</p>"#
        } else {
            milk = ""
        }
        return """
            <section class="card">
              <h2>咖啡</h2>
              <p>\(escape(choice))</p>
              \(milk)
            </section>
            """
    }

    private static func mealCard(_ slot: MealSlot, _ details: DayDetails) -> String {
        let meal = details.menu.meals[slot]
        let label = slot == .first ? "第一餐" : "第二餐"
        let time = details.plan.isAway ? "" : (slot == .first ? " · 12:00–13:00" : " · 17:00 左右")
        let milk = details.coffee.milkFromMeals[slot] ?? [:]
        let foods = meal.foods.map { food in
            let stock = food.pantryID == nil ? "" : #" <small class="pill stock">库存</small>"#
            let amount: String
            if let used = milk[food.id], let grams = food.grams {
                let withMeal = grams > used ? "随餐 \(grams - used) 克<br>" : ""
                amount = "\(withMeal)拿铁用 \(used) 克"
            } else {
                amount = escape(food.amount)
            }
            return "<li><span>\(escape(food.name))\(stock)</span><span>\(amount)</span></li>"
        }.joined()
        let shake = meal.usesRuofan ? """
            <aside class="shake">
              <p><b>\(escape(RuofanShake.variant))</b></p>
              <p>\(escape(RuofanShake.preparation))</p>
              <p>\(escape(RuofanShake.nutrition))</p>
              <p>\(escape(RuofanShake.otherNutrition))</p>
            </aside>
            """ : ""
        let recorded = details.menu.confirmed.contains(slot) ? #"<p class="muted">已确认吃完</p>"# : ""
        let nutrition = meal.measuredNutrition.map {
            #"<p class="meal-nutrition muted">约 \#($0.roundedCalories) 大卡 · 蛋白质约 \#($0.roundedProtein) 克</p>"#
        } ?? ""
        return """
            <section class="card">
              <p class="section-label muted">\(label)\(time)</p>
              <h2>\(escape(meal.title))</h2>
              \(nutrition)
              <ul class="items">\(foods)</ul>
              \(shake)
              \(recorded)
            </section>
            """
    }

    private static func mealHeading(_ snack: LateSnackPlan?) -> String {
        let actions: String
        if let snack {
            let progress = "\(snack.confirmedCount)/\(MealSlot.allCases.count) 餐已确认"
            actions = """
                <span class="muted">\(progress)</span>
                <a class="control" href="#late-snack">\(LateSnackPlan.timeLabel) 加餐</a>
                """
        } else {
            actions = ""
        }
        return """
            <div class="meal-heading"><h2>两餐记录</h2>\(actions)</div>
            """
    }

    private static func snackCard(_ plan: LateSnackPlan?) -> String {
        guard let plan else { return "" }
        let content: String
        if let recorded = plan.recorded {
            let total = plan.totalLabel.map { #"<p class="muted">\#(escape($0))</p>"# } ?? ""
            content = """
                <p class="section-label">已记录加餐</p>
                \(snackOption(recorded))
                \(total)
                """
        } else {
            let intake = plan.intakeLabel.map { #"<p class="snack-intake">\#(escape($0))</p>"# } ?? ""
            let choices = plan.choices.enumerated().map { index, choice in
                snackOption(choice, label: choice.usesStock ? "库存优先" : (index == 0 ? "备选搭配" : "合理搭配"))
            }.joined()
            let options = choices.isEmpty ? "" : #"<div class="snack-options">\#(choices)</div>"#
            content = """
                \(intake)
                <p class="muted">\(escape(plan.message))</p>
                \(options)
                """
        }
        return """
            <section class="card snack-card" id="late-snack">
              <div class="meal-heading"><h2>晚间加餐</h2><span class="pill">\(LateSnackPlan.timeLabel) · 按需</span></div>
              \(content)
            </section>
            """
    }

    private static func snackOption(_ snack: LateSnack, label: String? = nil) -> String {
        let mode = label.map { #"<p class="snack-mode">\#(escape($0))</p>"# } ?? ""
        let stock = snack.stockUsageText.map { #"<p class="snack-stock">\#(escape($0))</p>"# } ?? ""
        return """
        <div class="snack-option">
          \(mode)
          <h3>\(escape(snack.title))</h3>
          <p>\(escape(snack.portions))</p>
          <p>\(escape(snack.nutritionLabel))</p>
          \(stock)
        </div>
        """
    }

    private static func pantryCard(_ pantry: [PantryItem], today: PlanDay) -> String {
        let items = pantry.map { item in
            let status: String
            if case .suitable = item.assessment {
                status = ""
            } else {
                status = " · 暂不排餐"
            }
            let date = item.deferredLabel(on: today).map { #"<br><small class="pill stock">\#(escape($0))</small>"# } ?? ""
            return "<li><span>\(escape(item.name))</span><span>\(escape(item.amountText + status))\(date)</span></li>"
        }.joined()
        let list = pantry.isEmpty ? #"<p class="muted">还没添加食材。</p>"# : "<ul class=\"items\">\(items)</ul>"
        return """
            <details class="card pantry">
              <summary>家里食材</summary>
              \(list)
            </details>
            """
    }

    private static func escape(_ value: String) -> String {
        value.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }

    private static let styles = """
        :root { color-scheme:light dark; --canvas:#f2f1f6; --card:#fff; --text:#2d3142; --muted:#585967; --evening:#eceaf5;
          --line:#e2dfe9; --wash:#fce6dd; --accent:#864128; --orange:#ef8354; }
        @media (prefers-color-scheme:dark) {
          :root { --canvas:#1f2230; --card:#2d3142; --text:#f2f1f6; --muted:#cecad9; --line:#4b5064; --evening:#353447;
            --wash:#503a3b; --accent:#ffb496; }
        }
        * { box-sizing:border-box; }
        body { margin:0; background:var(--canvas); color:var(--text); font:16px/1.55 -apple-system,BlinkMacSystemFont,"PingFang SC","Microsoft YaHei",system-ui,sans-serif; }
        main { width:min(100%,780px); margin:auto; padding:24px 16px 40px; display:grid; gap:12px; }
        .heading { padding:2px 3px 0; }
        .app-name { color:var(--accent); font-size:.9rem; font-weight:650; }
        .date-line,.workout-title { display:flex; flex-wrap:wrap; align-items:baseline; gap:12px; }
        h1,h2,p { margin:0; }
        h1 { font-size:clamp(2rem,8vw,3rem); letter-spacing:-.04em; line-height:1.2; margin:4px 0; }
        h2 { font-size:1.17rem; line-height:1.35; }
        .muted { color:var(--muted); }
        .pill { display:inline-block; border-radius:99px; padding:3px 10px; background:var(--wash); color:var(--accent); font-size:.78rem; font-weight:650; }
        .stock { padding:1px 6px; }
        .stock-note { border-radius:10px; padding:9px 12px; background:var(--wash); color:var(--accent); font-size:.9rem; }
        .day-nav { display:grid; grid-template-columns:repeat(3,minmax(0,1fr)); gap:8px; }
        .control,input { min-height:44px; border:1px solid var(--line); border-radius:10px; background:var(--card); color:var(--text); font:inherit; }
        .control { display:grid; place-items:center; padding:7px 11px; text-decoration:none; white-space:nowrap; cursor:pointer; }
        .today { background:var(--wash); color:var(--accent); }
        .card { padding:18px; border:1px solid var(--line); border-radius:16px; background:var(--card); min-width:0; }
        .card p + p,.card h2 + p { margin-top:4px; }
        .workout { background:#2d3142; color:#f2f1f6; border-color:#464a60; border-top:3px solid var(--orange); }
        .workout-title { margin:5px 0; }
        .workout-title h2 { font-size:1.4rem; }
        .workout p,.workout-title span { color:#dedce7; }
        .section-label,.workout-title span,.guide,.shake,.items,.week,.meal-nutrition,form { font-size:.9rem; }
        .lesson { display:inline-flex; align-items:center; min-height:44px; color:#ffb496; }
        .attribution { color:inherit; }
        .meals { display:grid; gap:12px; }
        .meal-heading { display:flex; flex-wrap:wrap; align-items:center; gap:10px; justify-content:space-between; }
        .meal-heading > h2 { margin-right:auto; }
        .meal-heading > span { font-size:.85rem; }
        .meal-heading > .control { font-size:.9rem; }
        .snack-card { display:grid; gap:9px; background:var(--evening); }
        .snack-intake { font-size:.88rem; font-weight:650; }
        .snack-options { display:grid; grid-template-columns:repeat(auto-fit,minmax(min(100%,215px),1fr)); gap:8px; }
        .snack-option { background:var(--card); border-radius:11px; padding:10px 12px; }
        .snack-option h3 { font-size:.98rem; margin:0 0 4px; }
        .snack-option p { font-size:.88rem; color:var(--muted); }
        .snack-option .snack-mode { font-size:.78rem; font-weight:650; margin-bottom:4px; }
        .snack-option .snack-stock { color:var(--accent); }
        @media (min-width:660px) { main { padding:32px 24px 46px; } .meals { grid-template-columns:repeat(2,minmax(0,1fr)); align-items:start; } }
        .items,.week { padding:0; margin:10px 0 0; list-style:none; }
        .items li { display:grid; grid-template-columns:minmax(0,1fr) auto; align-items:baseline; gap:12px; border-top:1px solid var(--line); padding:9px 0; overflow-wrap:anywhere; }
        .items li span:last-child { text-align:right; color:var(--muted); }
        .shake { margin:7px 0 2px; background:var(--wash); padding:12px; border-radius:10px; }
        .guide { padding:1px 3px; }
        .week { display:grid; gap:4px; }
        .week a { display:flex; align-items:center; justify-content:space-between; min-height:44px; gap:10px; border-radius:8px;
          padding:6px 8px; color:var(--text); text-decoration:none; }
        .week small { color:var(--muted); }
        .week a[aria-current] { background:var(--wash); color:var(--accent); }
        .day-nav form { grid-column:1/-1; display:flex; align-items:center; flex-wrap:wrap; gap:8px; }
        .day-nav input { flex:1; min-width:9em; max-width:100%; padding:6px 8px; }
        summary { cursor:pointer; min-height:44px; align-content:center; font-weight:650; }
        :focus-visible { outline:3px solid var(--accent); outline-offset:2px; }
        """
}
