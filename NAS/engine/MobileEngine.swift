import Foundation

struct EngineRequest: Decodable {
    enum Mode: String, Decodable { case validate, view, action }
    let mode: Mode
    let document: SyncDocument
    let today, day: String?
    let action: MobileAction?
}

struct EngineResponse: Encodable {
    var document: SyncDocument?
    var view: MobileView?
    var error: String?
}

@main
enum MobileEngine {
    static func execute(_ request: EngineRequest) throws -> EngineResponse {
        var document = request.document
        try document.validate()
        if request.mode == .validate { return EngineResponse(document: document) }
        let today = try validatedDay(request.today ?? "")
        let day = try validatedDay(request.day ?? today.key)
        if request.mode == .action {
            guard let action = request.action else { throw PlannerFailure("没有收到操作。") }
            document = try action.apply(to: document, day: day, today: today)
            try document.validate()
        }
        let context = try PlannedDay(document: document, day: day, today: today)
        return EngineResponse(document: request.mode == .action ? document : nil, view: MobileView(context))
    }

    static func main() {
        let response: EngineResponse
        do {
            let data = FileHandle.standardInput.readDataToEndOfFile()
            let request = try JSONDecoder().decode(EngineRequest.self, from: data)
            response = try execute(request)
        } catch let error as PlannerFailure {
            response = EngineResponse(error: error.message)
        } catch let error as NutritionProfileError {
            response = EngineResponse(error: error.errorDescription ?? "饮食目标不适用。")
        } catch let error as SyncDocument.Invalid {
            response = EngineResponse(error: error.errorDescription ?? "同步资料无效。")
        } catch {
            response = EngineResponse(error: "数据格式或内容无效，请刷新后重试。")
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        FileHandle.standardOutput.write((try? encoder.encode(response)) ?? Data(#"{"error":"无法生成餐单。"}"#.utf8))
    }
}
