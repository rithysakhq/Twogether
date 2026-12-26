import Foundation
#if DEBUG && (targetEnvironment(simulator) || os(macOS))
import PostgREST
#endif

public protocol Letters: Sendable {
    func requestCode(_ email: String) async throws
    func verify(_ email: String, code: String) async throws -> Session
    func signOut(_ session: Session) async
    func post(_ envelope: Envelope, as session: Session) async throws -> Data
}

public extension Letters {
    func snapshot(_ envelope: Envelope, as session: Session) async throws -> Snapshot {
        try JSONDecoder().decode(Snapshot.self, from: await post(envelope, as: session)).validated(for: session)
    }

    func page(_ args: [String: String], as session: Session) async throws -> Page {
        let data = try await post(Envelope(.history, args), as: session)
        let page = try JSONDecoder().decode(Page.self, from: data)
        guard page.pairId == args["pair"], page.memories.allSatisfy(\.unlocked) else { throw ServiceError.invalid }
        return page
    }
}

#if DEBUG && (targetEnvironment(simulator) || os(macOS))
private final class LocalTransport: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                    completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

/// The adapter has no environment override, credentials, analytics or remote fallback.
/// Development uses a local GoTrue-compatible OTP gateway and Supabase Swift's PostgREST client.
public actor LetterService: Letters {
    private let root = URL(string: "http://127.0.0.1:47832")!
    private let http: URLSession
    private struct Failure: Decodable { let error: String? }

    public static let enabled = true

    public init() {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 7
        configuration.timeoutIntervalForResource = 12
        http = URLSession(configuration: configuration, delegate: LocalTransport(), delegateQueue: nil)
    }

    private func check(_ data: Data, status: Int) throws -> Data {
        if status == 401 { throw ServiceError("signed_out") }
        if let code = try? JSONDecoder().decode(Failure.self, from: data).error { throw ServiceError(code) }
        guard (200..<300).contains(status) else { throw ServiceError.invalid }
        return data
    }

    private func auth(_ path: String, values: [String: String], token: String? = nil) async throws -> Data {
        var request = URLRequest(url: root.appending(path: "auth/v1/" + path))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
        request.httpBody = try JSONEncoder().encode(values)
        do {
            let (data, response) = try await http.data(for: request)
            return try check(data, status: (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch is URLError { throw ServiceError.offline }
    }

    public func requestCode(_ email: String) async throws {
        _ = try await auth("otp", values: ["email": email])
    }

    public func verify(_ email: String, code: String) async throws -> Session {
        let data = try await auth("verify", values: ["email": email, "token": code, "type": "email"])
        return try JSONDecoder().decode(Session.self, from: data)
    }

    public func signOut(_ session: Session) async {
        _ = try? await auth("logout", values: [:], token: session.accessToken)
    }

    public func post(_ envelope: Envelope, as session: Session) async throws -> Data {
        let client = PostgrestClient(
            url: root.appending(path: "rest/v1"),
            headers: ["Authorization": "Bearer " + session.accessToken],
            fetch: { [http] in
                let (data, response) = try await http.data(for: $0)
                if (response as? HTTPURLResponse)?.statusCode == 401 { throw ServiceError("signed_out") }
                return (data, response)
            },
            encoder: JSONEncoder(), decoder: JSONDecoder(), retryEnabled: false
        )
        do {
            let response = try await client.rpc("together_v1", params: envelope).execute()
            return try check(response.data, status: response.status)
        } catch let error as ServiceError { throw error }
        catch is URLError { throw ServiceError.offline }
        catch is CancellationError { throw CancellationError() }
        catch { throw ServiceError.invalid }
    }
}
#else
/// The standalone example has no network transport or authenticated session.
public actor LetterService: Letters {
    public static let enabled = false
    public init() {}
    public func requestCode(_ email: String) async throws { throw ServiceError("preview") }
    public func verify(_ email: String, code: String) async throws -> Session { throw ServiceError("preview") }
    public func signOut(_ session: Session) async {}
    public func post(_ envelope: Envelope, as session: Session) async throws -> Data {
        throw ServiceError("preview")
    }
}
#endif
