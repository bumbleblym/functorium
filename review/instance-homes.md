# Instance review

[The export identity change](https://github.com/bumbleblym/functorium/commit/cd5d54b9276ebc15fc4d73335dd5b34aca40536d)
made additional instance heads publicly nameable.
Exclusions fell from 105 to 71. The catalogue includes all 34 restored instances.

Count one declaration per class and fully qualified head. For example,
the `Max` and `Min` in the functor utilities each contribute a Semigroup
and a Monoid. Their namesakes in Data.Semigroup cannot supply those
dictionaries. The earlier count of 30 is four short. The count alone
does not establish which declarations were missed.
The utility `StateT` likewise differs from the one in transformers.
A shorter import for an existing declaration adds no instance.

The earlier filter rejected the word `Internal` in a path. Every module
below exposes its type in the locked package set. This makes the type
nameable at this version without promising stability. The original review
compiled a dictionary request for each class through a package-qualified
import, using `Int` for type parameters and `Maybe` for the underlying monad.
The [instance check](../test/public_homes.py) matches the removed register
entries with the pinned catalogue and checks this table against those keys.

| Exposed import | Type | Context | Classes | Rows |
| --- | --- | --- | --- | ---: |
| binary · Data.Binary.Get.Internal | Decoder | — | Functor | 1 |
| bytestring · Data.ByteString.Builder.Internal | Put | — | Applicative, Functor, Monad | 3 |
| containers · Data.Sequence.Internal | Digit | — | Foldable, Functor, Traversable | 3 |
| containers · Data.Sequence.Internal | Elem | — | Foldable, Functor, Traversable | 3 |
| containers · Data.Sequence.Internal | FingerTree | — | Foldable, Functor, Traversable | 3 |
| containers · Data.Sequence.Internal | Node | — | Foldable, Functor, Traversable | 3 |
| containers · Data.Set.Internal | Intersection a | Ord a | Semigroup | 1 |
| ghc-internal · GHC.Internal.Data.Functor.Utils | Max a | Ord a | Monoid, Semigroup | 2 |
| ghc-internal · GHC.Internal.Data.Functor.Utils | Min a | Ord a | Monoid, Semigroup | 2 |
| ghc-internal · GHC.Internal.Data.Functor.Utils | StateL s | — | Applicative, Functor | 2 |
| ghc-internal · GHC.Internal.Data.Functor.Utils | StateR s | — | Applicative, Functor | 2 |
| ghc-internal · GHC.Internal.Data.Functor.Utils | StateT s m | Monad m | Applicative, Functor, Monad | 3 |
| nonempty-containers · Data.Set.NonEmpty.Internal | MergeNESet a | — | Semigroup | 1 |
| text · Data.Text.Internal.Read | IParser t | — | Applicative, Functor, Monad | 3 |
| unordered-containers · Data.HashMap.Internal.Debug | Validity k | — | Monoid, Semigroup | 2 |

Each superclass is available under the displayed context. These rows
record GHC declarations. They confer no verdict about the class laws.
