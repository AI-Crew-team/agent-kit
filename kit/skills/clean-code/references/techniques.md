# Refactoring techniques

Six groups. Per technique: when to use it, then the steps. Run the tests after each step. Precedence in SKILL.md applies: no extraction that only forwards.

## Composing Methods

**Extract Method.** When: a block has a meaning and a name of its own and hides real complexity. Steps: 1. Pick the block. 2. Move it to a new method named for what it does. 3. Pass in the locals it reads, return the one it changes. 4. Replace the block with a call.

**Inline Method.** When: the body says no more than the name, or the method only forwards. Steps: 1. Check no subclass overrides it. 2. Replace each call with the body. 3. Delete the method.

**Replace Temp with Query.** When: a temp holds an expression that other code needs too. Steps: 1. Make the temp read-only. 2. Move the expression to a method. 3. Replace the temp with calls.

**Split Temporary Variable.** When: one temp is assigned twice for different purposes. Steps: 1. Rename the first use and its reads. 2. Declare a new variable for the second use.

**Remove Assignments to Parameters.** When: code assigns to a parameter. Steps: 1. Add a local. 2. Assign to it and read from it. 3. Leave the parameter alone.

**Replace Method with Method Object.** When: locals tangle a long method so it cannot be split. Steps: 1. Make a class holding the locals as fields. 2. Move the body into one method. 3. Split that body freely. 4. Call the object from the old method.

**Substitute Algorithm.** When: a clearer way to compute the same result exists. Steps: 1. Pin behaviour with tests. 2. Write the new version. 3. Swap and compare.

## Moving Features between Objects

**Move Method.** When: a method uses another class more than its own. Steps: 1. Copy it to the other class. 2. Adjust for the new home. 3. Delegate from the old one, then remove it.

**Move Field.** When: another class uses a field more than its own. Steps: 1. Create the field and accessors there. 2. Redirect users. 3. Delete the old field.

**Extract Class.** When: one class does two jobs and the parts have names. Steps: 1. Make the new class. 2. Move fields, then methods. 3. Link the old class to it.

**Inline Class.** When: a class does too little. Steps: 1. Move its members into the user. 2. Delete it.

**Hide Delegate.** When: callers chain through an object to reach another. Steps: 1. Add a method on the first object. 2. Point callers to it.

**Remove Middle Man.** When: a class only forwards. Steps: 1. Expose the delegate. 2. Call it directly. 3. Delete the forwarders.

**Introduce Foreign Method.** When: a library class lacks one method. Steps: 1. Write the method in the client with the library object as first parameter. 2. Comment that it belongs on the library class.

**Introduce Local Extension.** When: you need several missing methods. Steps: 1. Make a subclass or wrapper. 2. Add the methods. 3. Use it in place of the original.

## Organizing Data

**Encapsulate Field.** When: a field is public. Steps: 1. Make it private. 2. Add a getter and a setter. 3. Redirect users.

**Replace Data Value with Object.** When: a value has its own behaviour or rules. Steps: 1. Make a class around it. 2. Replace the field type. 3. Move related logic in.

**Change Value to Reference / Reference to Value.** When: many equal copies must share state (to reference), or a shared object is small and immutable (to value). Steps: 1. Add a factory or lookup. 2. Switch construction. 3. Adjust equality.

**Replace Array with Object.** When: array slots mean different things. Steps: 1. Make a class with named fields. 2. Replace each index with a field.

**Encapsulate Collection.** When: a getter hands out the live collection. Steps: 1. Return a read-only view. 2. Add add and remove methods. 3. Drop the setter.

**Replace Magic Number with Symbolic Constant.** When: a literal has a meaning. Steps: 1. Declare a named constant. 2. Replace each use.

**Replace Type Code with Class, Subclasses or State/Strategy.** When: a code controls behaviour. Steps: 1. Make a class per code (a subclass, or a state object when the code changes at run time). 2. Move code-specific behaviour into it. 3. Remove the code.

**Change Unidirectional Association to Bidirectional / back.** When: a link is needed in both directions, or one direction is unused. Steps: 1. Add or remove the back field. 2. Keep both sides in sync in one method.

## Simplifying Conditional Expressions

**Decompose Conditional.** When: a condition or its branches are hard to read. Steps: 1. Extract the condition to a named method. 2. Extract each branch if it has a meaning.

**Consolidate Conditional Expression.** When: several checks give the same result. Steps: 1. Combine with and/or. 2. Extract the combined test with a name.

**Consolidate Duplicate Conditional Fragments.** When: every branch ends with the same code. Steps: 1. Move it after the conditional.

**Remove Control Flag.** When: a boolean only steers a loop. Steps: 1. Use break, continue or return. 2. Delete the flag.

**Replace Nested Conditional with Guard Clauses.** When: special cases bury the main path. Steps: 1. Return early for each special case. 2. Leave the normal path flat.

**Replace Conditional with Polymorphism.** When: the same branch on type repeats. Steps: 1. Make a subclass per branch. 2. Move each branch into its override. 3. Make the base method abstract.

**Introduce Null Object.** When: callers check for null in many places. Steps: 1. Make a class with do-nothing behaviour. 2. Return it instead of null. 3. Delete the checks.

**Introduce Assertion.** When: code assumes something unstated. Steps: 1. Add an assertion for it. 2. Remove the explaining comment.

## Simplifying Method Calls

**Rename Method.** When: the name hides what it does. Steps: 1. Create the new name. 2. Redirect callers. 3. Remove the old name.

**Add Parameter / Remove Parameter.** When: a method needs more input, or ignores one. Steps: 1. Change the signature. 2. Update callers.

**Separate Query from Modifier.** When: a method returns a value and changes state. Steps: 1. Split into two methods. 2. Update callers.

**Parameterize Method.** When: methods differ only by a value. Steps: 1. Make one method with a parameter. 2. Replace the others.

**Replace Parameter with Explicit Methods.** When: a flag selects a branch. Steps: 1. One method per value. 2. Update callers.

**Preserve Whole Object.** When: callers pull several values from one object to pass in. Steps: 1. Pass the object. 2. Read the values inside.

**Replace Parameter with Method Call.** When: the callee can get the value itself. Steps: 1. Compute it inside. 2. Remove the parameter.

**Introduce Parameter Object.** When: the same parameters travel together. Steps: 1. Make a class for them. 2. Pass it. 3. Move related logic in.

**Remove Setting Method.** When: a field is set only at construction. Steps: 1. Remove the setter. 2. Set it in the constructor.

**Hide Method.** When: a method is used only inside its class. Steps: 1. Make it private.

**Replace Constructor with Factory Method.** When: construction needs a name or returns different types. Steps: 1. Add a factory. 2. Redirect callers. 3. Make the constructor private.

**Replace Error Code with Exception / Exception with Test.** When: a code signals failure (use an exception), or an exception covers a check callers could do first (use the check). Steps: 1. Change how failure is signalled. 2. Update callers.

## Dealing with Generalization

**Pull Up Field / Method / Constructor Body.** When: subclasses repeat a member. Steps: 1. Check they are identical. 2. Move to the superclass. 3. Delete the copies.

**Push Down Method / Field.** When: only one subclass uses a member. Steps: 1. Move it to that subclass. 2. Remove it from the superclass.

**Extract Subclass.** When: some behaviour applies to only some instances. Steps: 1. Make the subclass. 2. Move the members. 3. Create it where needed.

**Extract Superclass.** When: two classes share members. Steps: 1. Make the superclass. 2. Pull up the shared members.

**Extract Interface.** When: callers use only part of a class. Steps: 1. Declare the interface. 2. Implement it. 3. Type callers by it.

**Collapse Hierarchy.** When: a subclass adds almost nothing. Steps: 1. Merge it into its parent. 2. Delete it.

**Form Template Method.** When: subclasses have methods with the same steps and different details. Steps: 1. Split each into steps. 2. Pull the common skeleton up. 3. Leave the differing steps as overrides.

**Replace Inheritance with Delegation / Delegation with Inheritance.** When: a subclass uses little of its parent (to delegation), or a delegating class forwards nearly everything (to inheritance). Steps: 1. Add a field for the other class. 2. Forward or inherit. 3. Remove the old link.
