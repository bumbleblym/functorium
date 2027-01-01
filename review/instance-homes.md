# Instance review

In [the export identity change](https://github.com/bumbleblym/functorium/commit/cd5d54b)
the register fell from 105 rows to 71. All 34 removed exclusions have
a corresponding new instance, bringing 3,690 to 3,724. Re-keying a row
to a shorter import did not create another instance.

Each import below resolves to the actual head in the locked package
database. The old filter rejected the word `Internal` in the path. Each
module is exposed and exports the listed type. That makes it nameable
at this version without promising stability. For each row I checked the
published key against the removed exclusion and compiled a dictionary
request for each class through a package-qualified import. Where a
parameter was needed I used `Int`, and for the state transformer I used
`Maybe` as the underlying monad.

| Exposed import | Types | Declared instances for each type | Rows |
| --- | --- | --- | ---: |
| binary · Data.Binary.Get.Internal | Decoder | Functor | 1 |
| containers · Data.Sequence.Internal | Digit, Elem, FingerTree, Node | Functor, Foldable, Traversable | 12 |
| containers · Data.Set.Internal | Intersection a | Semigroup given Ord a | 1 |
| ghc-internal · GHC.Internal.Data.Functor.Utils | Max a, Min a | Semigroup and Monoid given Ord a | 4 |
| ghc-internal · GHC.Internal.Data.Functor.Utils | StateL s, StateR s | Functor, Applicative | 4 |
| ghc-internal · GHC.Internal.Data.Functor.Utils | StateT s m | Functor, Applicative and Monad given Monad m | 3 |
| text · Data.Text.Internal.Read | IParser t | Functor, Applicative, Monad | 3 |
| nonempty-containers · Data.Set.NonEmpty.Internal | MergeNESet a | Semigroup | 1 |
| bytestring · Data.ByteString.Builder.Internal | Put | Functor, Applicative, Monad | 3 |
| unordered-containers · Data.HashMap.Internal.Debug | Validity k | Semigroup, Monoid | 2 |

The extrema above belong to the functor utilities. An identically named
type in Data.Semigroup cannot supply their dictionaries. Likewise the
state transformer here is distinct from the transformers package's.
Every superclass is available under the displayed context. These rows
record GHC declarations. They confer no verdict about the class laws.
