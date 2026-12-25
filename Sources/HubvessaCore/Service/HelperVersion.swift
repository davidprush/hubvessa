// Which helper this is, and which form of proposals/ it knows.
public enum HelperVersion {
    public static let current = "0.6.0"
    /// 1 is what helpers up to 0.5.3 keep, without a mark. 2 adds proposals/.format-version; the proposals themselves are the same.
    public static let format = 2
}
