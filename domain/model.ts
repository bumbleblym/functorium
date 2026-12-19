// A versioned wire format. The keys of the concepts record are stable IDs.
export type Law = { name: string; equation: string }
export type Instance = { type: string; description: string }

type Documentation = {
  operations: string[]
  description: string
  definition: string
  alternative: string
  laws: Law[]
  instances: Instance[]
  example: { code: string; imports: string }
  detail: string
}

export type Concept<Package extends string> = Documentation &
  (
    | { kind: 'class'; package: Package; module: string }
    | {
        kind: 'presentation'
        source: { kind: 'class'; id: string } | { kind: 'paper'; title: string; url: string }
      }
  )

// Endpoints have a fixed semantic order, independent of layout and arrow direction.
export type Relationship<Class extends string, Form extends string> =
  | { kind: 'superclass'; superclass: Class; subclass: Class; constraint: string }
  | { kind: 'equivalence'; classId: Class; presentationId: Form; assumptions: string }
  | {
      kind: 'conceptual'
      basis: 'extension' | 'compatibility' | 'analogy'
      from: Class | Form
      to: Class | Form
      reason: string
    }

export type Comparison<Id extends string> = { left: Id; right: Id; text: string }

export type Catalogue<Class extends string, Form extends string, Package extends string> = {
  schemaVersion: 1
  packages: Record<Package, string>
  concepts: Record<Class | Form, Concept<Package>>
  relationships: Relationship<Class, Form>[]
  comparisons: Comparison<Class | Form>[]
}
