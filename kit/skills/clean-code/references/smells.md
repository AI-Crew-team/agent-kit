# Code smells

24 smells in 5 groups. Per smell: the signs, then the treatments (see `techniques.md`).

## Bloaters

Code that grew too large to work with.

**Long Method.** Signs: a function you must scroll; comments marking sections inside it; several levels of loops or branches; many local variables. Treatments: Extract Method (only for a piece with its own name and meaning), Replace Temp with Query, Introduce Parameter Object, Replace Method with Method Object, Decompose Conditional.

**Large Class.** Signs: many fields and methods; fields used by only some methods; a name like Manager or Handler that covers several jobs. Treatments: Extract Class, Extract Subclass, Extract Interface.

**Primitive Obsession.** Signs: strings or numbers standing for money, ranges, codes or ids; constants as type codes; the same validation repeated for one value. Treatments: Replace Data Value with Object, Introduce Parameter Object, Replace Type Code with Class, Replace Type Code with Subclasses, Replace Type Code with State/Strategy.

**Long Parameter List.** Signs: more than about four parameters; boolean flags; callers pass the same group of values together. Treatments: Replace Parameter with Method Call, Preserve Whole Object, Introduce Parameter Object.

**Hard-coded Value.** Signs: a literal value or magic number written in place, in code or in tests; text a person reads written in place. Only 0, 1, -1 and empty strings stand inline. Treatments: Replace Magic Number with Symbolic Constant; for text, an i18n key, or a named constant in a project without i18n.

**Data Clumps.** Signs: the same few fields or parameters appear together in several places; removing one makes the rest meaningless. Treatments: Extract Class, Introduce Parameter Object, Preserve Whole Object.

## Object-Orientation Abusers

Object features used wrongly or left unused.

**Switch Statements.** Signs: the same switch or if-else chain on a type or code in several places; adding a case means editing all of them. Treatments: Replace Conditional with Polymorphism, Replace Type Code with Subclasses, Replace Type Code with State/Strategy, Replace Parameter with Explicit Methods, Introduce Null Object.

**Logic in Template Condition.** Signs: logic in a Vue `v-if`, `v-else-if` or `v-show`, such as `v-if="entry.kind === MenuEntryKind.Separator"`. A lone `!name` is fine. Treatments: Decompose Conditional, into a computed (`isSeparator`); inside `v-for`, into a named function (`isSeparator(entry)`) or a child component.

**Temporary Field.** Signs: a field set only in some paths and null otherwise; code that checks whether the field is present before use. Treatments: Extract Class, Introduce Null Object.

**Refused Bequest.** Signs: a subclass ignores or overrides away most of what it inherits; it throws on inherited methods. Treatments: Replace Inheritance with Delegation, Extract Superclass.

**Alternative Classes with Different Interfaces.** Signs: two classes do the same job under different method names or signatures. Treatments: Rename Method, Move Method, Add Parameter, Parameterize Method, Extract Superclass.

## Change Preventers

One change forces many edits.

**Divergent Change.** Signs: one class is edited for unrelated reasons (a new database and a new report format both touch it). Treatments: Extract Class, Extract Superclass, Extract Subclass.

**Shotgun Surgery.** Signs: one small change touches many classes or files in the same way. Treatments: Move Method, Move Field, Inline Class.

**Parallel Inheritance Hierarchies.** Signs: adding a subclass in one hierarchy forces a matching subclass in another; class names share prefixes. Treatments: Move Method, Move Field, to make one hierarchy refer to the other and then drop it.

## Dispensables

Code whose absence would make things cleaner.

**Comments.** Signs: a comment explains what a confusing block does; a comment names a section of a function. Treatments: Extract Method, Rename Method, Introduce Assertion. A comment that says why is fine.

**Duplicate Code.** Signs: the same or near-same block in two places; two branches of a conditional do the same thing; sibling classes share a method body. Treatments: Extract Method, Pull Up Method, Pull Up Field, Form Template Method, Consolidate Duplicate Conditional Fragments, Substitute Algorithm.

**Lazy Class.** Signs: a class with little behaviour that no longer earns its place; a thin wrapper that only forwards. Treatments: Inline Class, Collapse Hierarchy.

**Data Class.** Signs: a class with only fields and accessors; other classes do all the work on its data. Treatments: Encapsulate Field, Encapsulate Collection, Move Method, Extract Method, Remove Setting Method, Hide Method.

**Dead Code.** Signs: unused variable, parameter, method, class or branch; a condition that can never be true. Treatments: delete it, Inline Class, Collapse Hierarchy, Remove Parameter.

**Speculative Generality.** Signs: an abstract class, hook, parameter or interface with one user or none, added for a future need. Treatments: Collapse Hierarchy, Inline Class, Inline Method, Remove Parameter, Rename Method.

## Couplers

Too much coupling between classes, or delegation gone too far.

**Feature Envy.** Signs: a method calls another object's getters more than it uses its own data. Treatments: Move Method, Extract Method then Move Method.

**Inappropriate Intimacy.** Signs: two classes reach into each other's private parts or call each other in both directions. Treatments: Move Method, Move Field, Change Bidirectional Association to Unidirectional, Extract Class, Hide Delegate, Replace Inheritance with Delegation.

**Message Chains.** Signs: `a.getB().getC().getD()`; a caller depends on the whole path. Treatments: Hide Delegate, Extract Method then Move Method.

**Middle Man.** Signs: most of a class's methods only call the same method on another object. Treatments: Remove Middle Man, Inline Method.

**Incomplete Library Class.** Signs: a library class lacks a method you need, and you cannot edit it; helper functions for it are scattered. Treatments: Introduce Foreign Method, Introduce Local Extension.
