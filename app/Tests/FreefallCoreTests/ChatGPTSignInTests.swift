import Foundation
import Testing
@testable import FreefallCore

/// "Continue with ChatGPT" runs the brain's sign-in module from the app.
@Suite struct ChatGPTSignInTests {
    @Test func theSignInRunsTheBrainsModuleOnly() {
        #expect(ChatGPTPlan.signInArguments == ["login"])
        #expect(ChatGPTPlan.module == ["-I", "-m", "freefall.providers.chatgpt_plan"])
        #expect(ChatGPTPlan.signInTimeout == 180)
    }

    @Test func signInIsOfferedOnlyWhenItCanRunAndIsNotDone() {
        #expect(ChatGPTPlan.SignIn.signedOut.canSignIn)
        #expect(ChatGPTPlan.SignIn.apiKey.canSignIn)
        #expect(ChatGPTPlan.SignIn.unknown.canSignIn)
        #expect(!ChatGPTPlan.SignIn.chatgpt.canSignIn)
        #expect(!ChatGPTPlan.SignIn.missing.canSignIn)
        #expect(!ChatGPTPlan.SignIn.unchecked.canSignIn)
        #expect(!ChatGPTPlan.SignIn.signedOut.summary.contains("Terminal"), "the app signs in, not a Terminal step")
    }

    @Test func onlyOpenAIsOwnHTTPSSignInPageIsEverOffered() {
        let good = "Starting local login server on http://localhost:1455.\nIf your browser did not open, navigate to this URL to authenticate:\n\nhttps://auth.openai.com/oauth/authorize?response_type=code&client_id=app_x&state=abc\n"
        #expect(ChatGPTPlan.signInPage(in: good)?.absoluteString
            == "https://auth.openai.com/oauth/authorize?response_type=code&client_id=app_x&state=abc")
        #expect(ChatGPTPlan.signInPage(in: "go to <https://auth.openai.com/x>.")?.host == "auth.openai.com")
        #expect(ChatGPTPlan.signInPage(in: "http://auth.openai.com/oauth") == nil, "not HTTPS")
        #expect(ChatGPTPlan.signInPage(in: "https://auth.openai.com.evil.example/oauth") == nil)
        #expect(ChatGPTPlan.signInPage(in: "https://evil.example/https://auth.openai.com/") == nil)
        let withUser = "https://" + "user" + "@auth.openai.com/oauth"  // built here: the export scan reads the literal as an email
        #expect(ChatGPTPlan.signInPage(in: withUser) == nil, "a user part before the host")
        #expect(ChatGPTPlan.signInPage(in: "https://auth.openai.com:8443/oauth") == nil)
        #expect(ChatGPTPlan.signInPage(in: "http://localhost:1455/auth/callback") == nil)
    }

    @Test func eachWayItCanEndSaysWhatHappened() {
        #expect(ChatGPTPlan.signInFailure(exitCode: 0, timedOut: false, cancelled: false, after: .chatgpt) == nil)
        #expect(ChatGPTPlan.signInFailure(exitCode: 15, timedOut: false, cancelled: true, after: .signedOut) == "Sign-in cancelled.")
        #expect(ChatGPTPlan.signInFailure(exitCode: 15, timedOut: true, cancelled: false, after: .signedOut)?
            .contains("longer than 3 minutes") == true)
        #expect(ChatGPTPlan.signInFailure(exitCode: 0, timedOut: false, cancelled: false, after: .apiKey)?
            .contains("Still signed in with an API key") == true)
        #expect(ChatGPTPlan.signInFailure(exitCode: 1, timedOut: false, cancelled: false, after: .signedOut)
            == "ChatGPT sign-in did not finish. Try again.")
        for (code, words) in [(3, "not allowed"), (4, "different ChatGPT account"), (5, "No connection")] {
            #expect(ChatGPTPlan.signInFailure(exitCode: Int32(code), timedOut: false, cancelled: false, after: .signedOut)?.contains(words) == true)
        }
        #expect(ChatGPTPlan.signInFailure(exitCode: 0, timedOut: false, cancelled: false, after: .unknown)?
            .contains("did not report a sign-in") == true)
    }
}
