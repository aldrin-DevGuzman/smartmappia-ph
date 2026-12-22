import useScrollToHash from "../hooks/useScrollToHash";

// Mounted once inside the router rather than inside each page's Navbar.
// A page-local scroll hook forgets the previous location whenever navigation
// swaps the Navbar instance (e.g. / -> /services), which is exactly when the
// scroll reset is needed.
export default function ScrollToHash() {
  useScrollToHash();
  return null;
}
