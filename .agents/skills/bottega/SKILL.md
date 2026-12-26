---
name: bottega
description: How to write a module of Bottega, the total language with dependent types of avit-io (files .bottega) - the type, the TODO, the goal, one constructor at a time, and the simplest proof that holds. Use it every time you write or change a .bottega file, when a module does not check, and when someone asks to state or prove something in Bottega (scrivere un modulo, dimostrare, un TODO, recursion is not structural, missing case).
---

# Writing Bottega

You do not write a program and then see if it checks. You say its type, leave a hole, and answer what
the kernel asks, a constructor at a time. When nothing is asked any more, it is done.

## In order

1. **The type.** Write the `claim`, and read it aloud: it is a sentence. If it is not what you want to
   say, no body will mend it.
2. **The hole.** Write the `define` with `TODO` for body, and check the module:

   ```sh
   make check M=book/03-functions.bottega
   ```

   The kernel answers with what you have, and under the line what it wants.

   ```racket
   (claim +-zero (Π ((n Nat)) (≡ (+ n 0) n)))
   (define (+-zero n) TODO)
   ; => n : Nat
   ```

3. **The argument to take apart.** The one that the functions in the goal take apart: `+` looks at
   its first, so here it is `n`. One clause for each constructor, a `TODO` in each.
4. **A hole at a time.** Read the goal of the clause, not of the whole. If the two sides are now the
   same, it is `refl`. If they are the same under a constructor, it is `cong` of what holds for the
   smaller part, and that is the call to itself.

   ```racket
   (claim +-zero (Π ((n Nat)) (≡ (+ n 0) n)))
   (define (+-zero n)
     (match n
       (zero     refl)
       ((add1 k) (cong add1 (+-zero k)))))
   ```

5. **A fact beside it.** For a function, one or two `claim`s that `auto` proves by computing. They are
   its examples, and they cannot go stale.

   ```racket
   (claim double (→ Nat Nat))
   (define (double n)
     (match n
       (zero     zero)
       ((add1 k) (add1 (add1 (double k))))))

   (claim double-of-three (≡ (double 3) 6))
   (define double-of-three auto)
   ```

## The simplest that holds

- **Take the least that works, in this order**: `refl`, `auto`, `cong`, a `match`, `trans` and `sym` in a
  chain, `transport`. If you get to the last one, look at the definitions first: often it is a
  function that takes apart the wrong argument.
- **`match`, not an eliminator written by hand.** They are the same thing, and the first is read.
- **A helper has a name if the name says something** that its body does not. One that is `add1` with
  another name is `add1`.
- **An index if it takes a case away.** `(Vec A n)` is worth it where `n` makes `nil` impossible, and
  someone was going to handle it. Otherwise it is a `List`, and a theorem apart.
- **Data that cannot be senseless**, before proofs that it is not: see the skill `in-and-out`. For what can be
  decided, a field `(So (≤? 2 n))` that `auto` fills.
- **No implicit argument written, no `the`,** until the kernel asks for one.
- Lemmas go before who uses them, and a name says what it states: `+-zero`, `double-of-three`.

## When it says no

| It says                                       | What it is, and what you do                                       |
|-----------------------------------------------|-------------------------------------------------------------------|
| `expected A, found B`                         | with `refl`: the two sides do not compute to the same. Take apart what is stopping one |
| `recursion is not structural`                 | in every call the same argument has to be a piece of what `match` opened |
| `match on a computed value: it cannot call f` | a `match` on something that is not an argument cannot call the define. Give the value to a helper that takes it as an argument |
| `missing case (f …)`                          | write that clause. If it cannot be, `()` in its place, and the kernel says if it is so |
| `() is not absurd: k is possible`             | `k` can be there; or there is a stuck function, and nobody knows that its values differ |
| `T is open`                                   | a `match` on a `data` with `#:open` always has the case `_`       |
| `does not occur strictly positively`          | the type is on the left of an arrow in its own constructor. Change the data: there is no way around |
| `they differ in their universe levels`        | a type that holds types is in `(Type 1)`                          |

**Do not go around a no.** Not with a weaker `claim` that says nothing, and not by taking the theorem away.
If what you were asked to prove does not hold, say so, with the case where it fails.

## What it cannot do

- Texts are opaque: `concat`, `split` and the others compute on literals only. Of a text that is
  not known nothing is proved but what does not depend on it.
- In Emacs a function that calls itself uses the stack: over some hundreds of elements, when it is not compiled, it
  stops. For long lists let Emacs do the loop, and Bottega say what is done with one.
- A module has no effects: it gives data, and who calls does what they say.

## Before saying it is done

`make check M=…` on the module and on who requires it, and no `TODO` left. Say what is proved, in words,
and what is only an example. Read the `claim`s once more: the kernel checks that they are proved, not
that they are what was wanted.
