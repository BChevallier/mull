extension Journal {
  /// Starts `work` the first time it's called on this journal, never again, and waits until
  /// it's done. The app's startup lookups (book enrichment, growing collections, cover prefetch)
  /// go to the network; a window is rebuilt at every zoom change and each Mac window starts its
  /// own, which would otherwise start them again.
  ///
  /// The work runs in its own task: a window rebuilt mid-way cancels only its wait, not the
  /// work. A later caller waits for the same work. The work keeps its own retry state (e.g.
  /// which books were looked up), so what fails is retried at the next launch.
  public func onceAtLaunch(_ work: @escaping @MainActor () async -> Void) async {
    if launchWork == nil {
      launchWork = Task { await work() }
    }
    await launchWork?.value
  }
}
