//go:build ignore

// Hard-coded value check for Go, on the standard library only. code-checks.mjs runs it with the project's own go:
//
//	go run literals.go [--no-text]
//
// Standard input holds, separated by NUL, the project root and then the files to check. It prints a JSON list of
// file, line, key and message, and fails when a file cannot be read or parsed. What it allows: ../README.md.
package main

import (
	"encoding/json"
	"fmt"
	"go/ast"
	"go/constant"
	"go/parser"
	"go/token"
	"io"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"unicode"
	"unicode/utf8"
)

const (
	noTextFlag    = "--no-text"
	separator     = "\x00"
	exitCannot    = 2
	testingPath   = "testing"
	runMethod     = "Run"
	testType      = "T"
	benchType     = "B"
	namedByValue  = "named-by-value:"
	messageNamed  = "constant %s is named after its value: name what the value means"
	messageValue  = "hard-coded value %s: name it as a const, or for text a person reads use an i18n key"
	cannotFormat  = "%s: %v\n"
	notUTF8       = "not UTF-8 text"
	returnMark    = "\r"
	digits        = "0123456789"
	underscore    = "_"
	minus         = "-"
	zeroImaginary = "0i"
	single        = 1
	pathSeparator = "/"
	teens         = 20
	base          = 10
	perHundred    = 100
	perThousand   = 1000
	limit         = 1000000
	wordHundred   = "hundred"
	wordThousand  = "thousand"
)

var (
	generated = regexp.MustCompile(`^// Code generated .* DO NOT EDIT\.$`)
	smallName = []string{
		"zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven", "twelve",
		"thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen",
	}
	tensName = []string{"", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"}
	// calls a package-level var needs, whose arguments Go cannot make constant there
	allowedCalls = map[string]map[string]bool{
		"regexp": {"MustCompile": true, "MustCompilePOSIX": true},
		"errors": {"New": true},
	}
)

type finding struct {
	File    string `json:"file"`
	Line    int    `json:"line"`
	Key     string `json:"key"`
	Message string `json:"message"`
}

type checker struct {
	textMode bool
	name     string
	files    *token.FileSet
	imports  map[string]string // local name of a package to its path
	allowed  map[*ast.BasicLit]bool
	found    []finding
}

// words is the English spelling of a number as a name would hold it, such as "twentyfive".
func words(n int64) string {
	switch {
	case n < 0 || n >= limit:
		return ""
	case n < teens:
		return smallName[n]
	case n < perHundred:
		if n%base == 0 {
			return tensName[n/base]
		}
		return tensName[n/base] + smallName[n%base]
	case n < perThousand:
		if n%perHundred == 0 {
			return smallName[n/perHundred] + wordHundred
		}
		return smallName[n/perHundred] + wordHundred + words(n%perHundred)
	case n%perThousand == 0:
		return words(n/perThousand) + wordThousand
	default:
		return words(n/perThousand) + wordThousand + words(n%perThousand)
	}
}

func namedAfter(name, value string) bool {
	if strings.HasSuffix(name, value) {
		before := strings.TrimSuffix(name, value)
		return before == "" || !strings.ContainsAny(before[len(before)-single:], digits)
	}
	number, err := strconv.ParseInt(value, 0, 0)
	if err != nil {
		return false
	}
	spelled := strings.ToLower(strings.ReplaceAll(name, underscore, ""))
	if number == perHundred && spelled == wordHundred || number == perThousand && spelled == wordThousand {
		return true
	}
	return spelled != "" && spelled == words(number)
}

// integerIn is the decimal form of the integer an expression is, also behind a sign, parentheses or a conversion.
func integerIn(expr ast.Expr) (string, bool) {
	switch node := expr.(type) {
	case *ast.BasicLit:
		if node.Kind != token.INT {
			return "", false
		}
		return constant.MakeFromLiteral(node.Value, node.Kind, 0).ExactString(), true
	case *ast.ParenExpr:
		return integerIn(node.X)
	case *ast.UnaryExpr:
		value, ok := integerIn(node.X)
		return strings.TrimPrefix(value, minus), ok
	case *ast.CallExpr:
		if len(node.Args) == single {
			return integerIn(node.Args[0])
		}
	}
	return "", false
}

func (c *checker) report(pos token.Pos, key, message string) {
	line := c.files.PositionFor(pos, false).Line
	c.found = append(c.found, finding{File: c.name, Line: line, Key: key, Message: message})
}

// allow lets every literal under node stand, function bodies and array lengths excepted.
func (c *checker) allow(node ast.Node) {
	ast.Inspect(node, func(child ast.Node) bool {
		switch found := child.(type) {
		case *ast.FuncLit:
			return false
		case *ast.ArrayType:
			c.allow(found.Elt)
			return false
		case *ast.BasicLit:
			c.allowed[found] = true
		}
		return true
	})
}

// allowArgument lets a literal argument stand, also one joined from several with +.
func (c *checker) allowArgument(expr ast.Expr) {
	switch node := expr.(type) {
	case *ast.BasicLit:
		c.allowed[node] = true
	case *ast.ParenExpr:
		c.allowArgument(node.X)
	case *ast.BinaryExpr:
		if node.Op == token.ADD {
			c.allowArgument(node.X)
			c.allowArgument(node.Y)
		}
	}
}

// packageOf is the path of the imported package an expression names, or "".
func (c *checker) packageOf(expr ast.Expr) string {
	ident, ok := expr.(*ast.Ident)
	if !ok || ident.Obj != nil {
		return ""
	}
	if path, imported := c.imports[ident.Name]; imported {
		return path
	}
	// no import of that name in the file: the name itself, as the standard packages used here are imported
	return ident.Name
}

// packageValue handles a value of a package-level var that Go cannot make a constant.
func (c *checker) packageValue(expr ast.Expr) {
	switch node := expr.(type) {
	case *ast.ParenExpr:
		c.packageValue(node.X)
	case *ast.UnaryExpr:
		if node.Op == token.AND {
			c.packageValue(node.X)
		}
	case *ast.CompositeLit:
		for _, element := range node.Elts {
			c.allow(element)
		}
	case *ast.CallExpr:
		selector, ok := node.Fun.(*ast.SelectorExpr)
		if ok && allowedCalls[c.packageOf(selector.X)][selector.Sel.Name] {
			for _, argument := range node.Args {
				c.allowArgument(argument)
			}
		}
	}
}

func (c *checker) constants(decl *ast.GenDecl) {
	for _, spec := range decl.Specs {
		value, ok := spec.(*ast.ValueSpec)
		if !ok {
			continue
		}
		ast.Inspect(value, func(child ast.Node) bool {
			if found, ok := child.(*ast.BasicLit); ok {
				c.allowed[found] = true
			}
			return true
		})
		for i, name := range value.Names {
			if i >= len(value.Values) {
				break
			}
			if number, ok := integerIn(value.Values[i]); ok && namedAfter(name.Name, number) {
				c.report(name.Pos(), namedByValue+name.Name, fmt.Sprintf(messageNamed, name.Name))
			}
		}
	}
}

// isTest is true for a name declared as a *testing.T or *testing.B.
func (c *checker) isTest(expr ast.Expr) bool {
	ident, ok := expr.(*ast.Ident)
	if !ok || ident.Obj == nil {
		return false
	}
	field, ok := ident.Obj.Decl.(*ast.Field)
	if !ok {
		return false
	}
	pointer, ok := field.Type.(*ast.StarExpr)
	if !ok {
		return false
	}
	selector, ok := pointer.X.(*ast.SelectorExpr)
	return ok && c.packageOf(selector.X) == testingPath && (selector.Sel.Name == testType || selector.Sel.Name == benchType)
}

// structure marks the literals that may stand where they are.
func (c *checker) structure(file *ast.File) {
	for _, decl := range file.Decls {
		if general, ok := decl.(*ast.GenDecl); ok && general.Tok == token.VAR {
			for _, spec := range general.Specs {
				if value, ok := spec.(*ast.ValueSpec); ok {
					for _, expr := range value.Values {
						c.packageValue(expr)
					}
				}
			}
		}
	}
	ast.Inspect(file, func(node ast.Node) bool {
		switch found := node.(type) {
		case *ast.GenDecl:
			if found.Tok == token.CONST {
				c.constants(found)
			}
		case *ast.ImportSpec:
			c.allowed[found.Path] = true
		case *ast.Field:
			if found.Tag != nil {
				c.allowed[found.Tag] = true
			}
		case *ast.CallExpr:
			selector, ok := found.Fun.(*ast.SelectorExpr)
			if ok && selector.Sel.Name == runMethod && len(found.Args) > 0 && c.isTest(selector.X) {
				if title, ok := found.Args[0].(*ast.BasicLit); ok && title.Kind == token.STRING {
					c.allowed[title] = true
				}
			}
		}
		return true
	})
}

// plain is the key of a literal and whether it may be written anywhere.
func (c *checker) plain(node *ast.BasicLit) (string, bool) {
	switch node.Kind {
	case token.STRING:
		value, err := strconv.Unquote(node.Value)
		if err != nil {
			return node.Value, false
		}
		text := strings.TrimSpace(value) != "" && strings.IndexFunc(value, unicode.IsSpace) >= 0
		return strconv.Quote(value), value == "" || !c.textMode && text
	case token.INT, token.FLOAT:
		value := constant.MakeFromLiteral(node.Value, node.Kind, 0)
		zero := constant.Sign(value) == 0
		return node.Value, zero || constant.Compare(value, token.EQL, constant.MakeInt64(single))
	case token.IMAG:
		return node.Value, node.Value == zeroImaginary
	default:
		return node.Value, false
	}
}

func isGenerated(file *ast.File) bool {
	for _, group := range file.Comments {
		for _, comment := range group.List {
			if comment.Pos() < file.Package && generated.MatchString(strings.TrimRight(comment.Text, returnMark)) {
				return true
			}
		}
	}
	return false
}

func check(root, name string, textMode bool) ([]finding, error) {
	source, err := os.ReadFile(filepath.Join(root, name))
	if err != nil {
		return nil, err
	}
	if !utf8.Valid(source) {
		return nil, fmt.Errorf(notUTF8)
	}
	c := &checker{
		textMode: textMode,
		name:     name,
		files:    token.NewFileSet(),
		imports:  map[string]string{},
		allowed:  map[*ast.BasicLit]bool{},
	}
	file, err := parser.ParseFile(c.files, name, source, parser.ParseComments)
	if err != nil {
		return nil, err
	}
	if isGenerated(file) {
		return nil, nil
	}
	for _, spec := range file.Imports {
		path, err := strconv.Unquote(spec.Path.Value)
		if err != nil {
			return nil, err
		}
		local := path[strings.LastIndex(path, pathSeparator)+single:]
		if spec.Name != nil {
			local = spec.Name.Name
		}
		c.imports[local] = path
	}
	c.structure(file)
	ast.Inspect(file, func(node ast.Node) bool {
		if found, ok := node.(*ast.BasicLit); ok && !c.allowed[found] {
			if key, fine := c.plain(found); !fine {
				c.report(found.Pos(), key, fmt.Sprintf(messageValue, key))
			}
		}
		return true
	})
	sort.SliceStable(c.found, func(a, b int) bool { return c.found[a].Line < c.found[b].Line })
	return c.found, nil
}

func stop(name string, err error) {
	fmt.Fprintf(os.Stderr, cannotFormat, name, err)
	os.Exit(exitCannot)
}

func main() {
	textMode := true
	for _, argument := range os.Args[single:] {
		if argument == noTextFlag {
			textMode = false
		}
	}
	input, err := io.ReadAll(os.Stdin)
	if err != nil {
		stop(os.Args[0], err)
	}
	names := strings.Split(string(input), separator)
	root := names[0]
	found := []finding{}
	for _, name := range names[single:] {
		findings, err := check(root, name, textMode)
		if err != nil {
			stop(name, err)
		}
		found = append(found, findings...)
	}
	if err := json.NewEncoder(os.Stdout).Encode(found); err != nil {
		stop(os.Args[0], err)
	}
}
