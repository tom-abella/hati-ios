import Foundation

enum HatiConfig {
    /// Supabase URL and publishable (anon) key are kept in Shared/HatiConfig.local.swift,
    /// which is git-ignored so keys never land in the repo.
    /// Copy Shared/HatiConfig.local.swift.example to Shared/HatiConfig.local.swift and fill it in.
    static let supabaseURL = HatiLocalConfig.supabaseURL
    static let publishableKey = HatiLocalConfig.publishableKey
    static let appGroup = "group.com.abella-tl.hati"
}
