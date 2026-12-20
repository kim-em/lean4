/-!
Tests `Nat.gcd` on big operands (`Init.Data.Nat.Big.Gcd`), against Euclid's algorithm by `%`:
equal and adjacent numbers, consecutive Fibonacci numbers, powers of two, multiples, and
pseudo-random numbers with a common factor, from one to a hundred digits. Then checksums over the
results of further families (random operands of many sizes and size differences, large common
factors, Fibonacci numbers, numbers near powers of two, edge cases), whose expected values were
produced with the former GMP-based implementation.
-/

def rand (s : UInt64) : UInt64 := s * 6364136223846793005 + 1442695040888963407

/-- A pseudo-random number of `digits` 64-bit digits. -/
def mkNat (digits : Nat) (s : UInt64) : Nat × UInt64 := Id.run do
  let mut s := s
  let mut n := 0
  for _ in [0:digits] do
    s := rand s
    n := n * 2^64 + (s ^^^ (s >>> 29)).toNat
  return (n, s)

def euclid (a b : Nat) : Nat :=
  if _h : b = 0 then a else euclid b (a % b)
termination_by b
decreasing_by exact Nat.mod_lt _ (Nat.pos_of_ne_zero _h)

def fib (n : Nat) : Nat := Id.run do
  let mut a := 0
  let mut b := 1
  for _ in [0:n] do
    (a, b) := (b, a + b)
  return a

def check (name : String) (a b : Nat) : IO Bool := do
  let g := Nat.gcd a b
  if g != euclid a b || g != Nat.gcd b a then
    IO.println s!"{name}: gcd {a} {b} = {g}, expected {euclid a b}"
    return false
  return true

/-- A random number with `limbs` 64-bit digits. -/
def mkNatC (limbs : Nat) (s : UInt64) : Nat × UInt64 := Id.run do
  let mut s := s
  let mut n := 0
  for _ in [0:limbs] do
    s := rand s
    n := n * 2^64 + s.toNat
  return (n, s)

def P : Nat := 2^61 - 1

def mix (acc g : Nat) : Nat := (acc * 1000003 + g % P + g.log2) % P

def fibPair (n : Nat) : Nat × Nat := Id.run do
  let mut a := 0
  let mut b := 1
  for _ in [0:n] do
    (a, b) := (b, a + b)
  return (a, b)

def sizes : List Nat := [1, 2, 3, 4, 5, 7, 8, 9, 15, 16, 17, 31, 32, 33, 64, 100, 257]

/-- Checksums over families of results, produced with the former GMP-based implementation. -/
def checksums : IO Unit := do
  let mut s : UInt64 := 42
  -- random operands of all pairs of sizes
  let mut acc := 0
  for la in sizes do
    for lb in sizes do
      for _ in [0:2] do
        let (a, s') := mkNatC la s
        let (b, s') := mkNatC lb s'
        s := s'
        acc := mix acc (Nat.gcd a b)
  IO.println s!"random: {acc}"
  -- a common factor of each size
  acc := 0
  for lg in sizes do
    for la in [1, 2, 5, 40] do
      let (g, s') := mkNatC lg s
      let (a, s') := mkNatC la s'
      let (b, s') := mkNatC (la + (s'.toNat % 3)) s'
      s := s'
      acc := mix acc (Nat.gcd (g * a) (g * b))
      acc := mix acc (Nat.gcd (g * a) g)
      acc := mix acc (Nat.gcd (g * a + 1) (g * b))
  IO.println s!"common factor: {acc}"
  -- consecutive Fibonacci numbers and multiples of them
  acc := 0
  for n in [90, 93, 128, 129, 130, 1000, 4000, 20000] do
    let (a, b) := fibPair n
    acc := mix acc (Nat.gcd a b)
    acc := mix acc (Nat.gcd b a)
    acc := mix acc (Nat.gcd (a * 12345678901234567) (b * 12345678901234567))
    let (c, d) := fibPair (n + n / 2)
    acc := mix acc (Nat.gcd c a)
    acc := mix acc (Nat.gcd d (b * a))
  IO.println s!"fibonacci: {acc}"
  -- numbers near powers of two
  acc := 0
  for i in [63, 64, 65, 127, 128, 129, 192, 640, 4096] do
    for j in [1, 3, 32, 64, 65, 100] do
      acc := mix acc (Nat.gcd (2^i - 1) (2^(i + j) - 1))
      acc := mix acc (Nat.gcd (2^i) (2^(i + j) - 2^j))
      acc := mix acc (Nat.gcd (2^i + 1) (2^(2 * i + j) + 1))
      acc := mix acc (Nat.gcd (2^(i + j) - 1) (2^(i + j) - 3))
  IO.println s!"powers of two: {acc}"
  -- zero, equal operands and divisors
  acc := 0
  for l in sizes do
    let (a, s') := mkNatC l s
    let (b, s') := mkNatC 3 s'
    s := s'
    acc := mix acc (Nat.gcd a 0)
    acc := mix acc (Nat.gcd 0 a)
    acc := mix acc (Nat.gcd a a)
    acc := mix acc (Nat.gcd a (a * b))
    acc := mix acc (Nat.gcd (a * b) b)
    acc := mix acc (Nat.gcd (a + 1) a)
  IO.println s!"edge cases: {acc}"
  -- large operands
  let (g, s') := mkNatC 700 s
  let (a, s') := mkNatC 2300 s'
  let (b, _) := mkNatC 2299 s'
  let r := Nat.gcd (g * a) (g * b)
  IO.println s!"large: {r % P} {r.log2}"

def main : IO Unit := do
  let mut ok := true
  let mut s : UInt64 := 1
  for d in [1, 2, 3, 4, 5, 7, 8, 16, 17, 33, 64, 100] do
    for _ in [0:4] do
      let (x, s1) := mkNat d s
      let (y, s2) := mkNat d s1
      let (g, s3) := mkNat ((d + 1) / 2) s2
      let (z, s4) := mkNat (d + 3) s3
      s := s4
      ok := (← check "random" x y) && ok
      ok := (← check "common" (x * g) (y * g)) && ok
      ok := (← check "unbalanced" (z * g) (x * g)) && ok
      ok := (← check "equal" x x) && ok
      ok := (← check "adjacent" (x + 1) x) && ok
      ok := (← check "multiple" (x * y) x) && ok
      ok := (← check "zero" x 0) && ok
      ok := (← check "small" x (y % 1000003 + 1)) && ok
      ok := (← check "pow2" (x * 2 ^ (64 * d)) (y * 2 ^ 37)) && ok
  for n in [90, 93, 94, 95, 186, 187, 500, 1000, 3000] do
    ok := (← check "fib" (fib (n + 1)) (fib n)) && ok
    ok := (← check "fib2" (fib (n + 2) * fib n) (fib (n + 1) * fib n)) && ok
  for k in [64, 127, 128, 129, 191, 192, 193, 640] do
    ok := (← check "pow2-1" (2 ^ k - 1) (2 ^ (k / 2) - 1)) && ok
    ok := (← check "2^k" (2 ^ k) (2 ^ (k - 3) * 3)) && ok
  IO.println (if ok then "ok" else "FAILED")
  checksums
