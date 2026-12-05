class Swab < Formula
  desc "Clean up a Mac from the terminal: free disk space, memory and idle apps"
  homepage "https://github.com/jxnxts/faxina"
  license "MIT"
  head "https://github.com/jxnxts/faxina.git", branch: "main"

  depends_on macos: :sonoma
  uses_from_macos "swift" => :build

  def install
    system "swift", "build", "--disable-sandbox", "-c", "release", "--product", "swab"
    bin.install ".build/release/swab"
  end

  test do
    assert_match "swab", shell_output("#{bin}/swab --version")
    assert_match "Nothing was deleted", shell_output("#{bin}/swab clean logs --dry-run")
  end
end
